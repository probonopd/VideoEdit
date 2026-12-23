/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */
#include "Recognition.h"
#include "Lines.h"
#include "Stretches.h"

#include "ggml-backend.h"
#include "whisper.h"

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dirent.h>
#include <dlfcn.h>

/* What the libraries have to say goes nowhere, except for errors. That
 * goesOn() below ends a piece is none. */
static void logged(ggml_log_level level, const char *text, void *)
{
  if (level == GGML_LOG_LEVEL_ERROR
      && strstr(text, "encoder_begin_callback returned false") == NULL)
    fputs(text, stderr);
}

std::string prepareProcessor(const std::string &folder)
{
  whisper_log_set(logged, NULL);
  ggml_log_set(logged, NULL);
  /* No library from anywhere else, whatever the user's environment says. */
  unsetenv("GGML_BACKEND_PATH");
  ggml_backend_load_all_from_path(folder.c_str());
  ggml_backend_dev_t processor
    = ggml_backend_dev_by_type(GGML_BACKEND_DEVICE_TYPE_CPU);
  if (processor == NULL)
    return "";
  std::string features = "CPU";
  ggml_backend_reg_t library = ggml_backend_dev_backend_reg(processor);
  auto get = (ggml_backend_get_features_t)
    ggml_backend_reg_get_proc_address(library, "ggml_backend_get_features");
  if (get != NULL)
    for (ggml_backend_feature *f = get(library); f->name != NULL; f++)
      features += std::string(" ") + f->name;
  return features;
}

std::vector<std::string> brokenLibraries(const std::string &folder)
{
  std::vector<std::string> broken;
  DIR *directory = opendir(folder.c_str());
  while (struct dirent *entry = directory ? readdir(directory) : NULL)
    {
      std::string name = entry->d_name;
      if (name.compare(0, 11, "libggml-cpu") != 0)
        continue;
      void *library = dlopen((folder + "/" + name).c_str(), RTLD_NOW);
      if (library == NULL || dlsym(library, "ggml_backend_init") == NULL)
        broken.push_back(name);
    }
  if (directory != NULL)
    closedir(directory);
  return broken;
}

SpeechDetector::SpeechDetector(const std::string &modelPath)
{
  whisper_vad_context_params parameters = whisper_vad_default_context_params();
  parameters.n_threads = 1;
  parameters.use_gpu = false;
  context = whisper_vad_init_from_file_with_params(modelPath.c_str(),
                                                   parameters);
  if (context != NULL)
    forget();
}

SpeechDetector::~SpeechDetector()
{
  if (context != NULL)
    whisper_vad_free(context);
}

void SpeechDetector::forget()
{
  whisper_vad_reset_state(context);
}

void SpeechDetector::judge(const float *samples, size_t count,
                           std::vector<float> &probabilities)
{
  if (count == 0
      || !whisper_vad_detect_speech_no_reset(context, samples, (int)count))
    return;
  const float *found = whisper_vad_probs(context);
  probabilities.insert(probabilities.end(), found,
                       found + whisper_vad_n_probs(context));
}

/* Which parts of the network look at the place of a word in the sound
 * depends on the model; its sizes say which one it is. */
static bool alignmentOfModel(const std::string &path,
                             whisper_alignment_heads_preset &preset)
{
  int32_t head[11];
  FILE *file = fopen(path.c_str(), "rb");
  if (file == NULL)
    return false;
  bool complete = fread(head, sizeof head, 1, file) == 1;
  fclose(file);
  if (!complete || head[0] != 0x67676d6c)
    return false;
  int words = head[1], hearing = head[5], writing = head[9];
  bool english = words == 51864;
  switch (writing)
    {
      case 4:
        preset = hearing == 32 ? WHISPER_AHEADS_LARGE_V3_TURBO
          : english ? WHISPER_AHEADS_TINY_EN : WHISPER_AHEADS_TINY;
        break;
      case 6:
        preset = english ? WHISPER_AHEADS_BASE_EN : WHISPER_AHEADS_BASE;
        break;
      case 12:
        preset = english ? WHISPER_AHEADS_SMALL_EN : WHISPER_AHEADS_SMALL;
        break;
      case 24:
        preset = english ? WHISPER_AHEADS_MEDIUM_EN : WHISPER_AHEADS_MEDIUM;
        break;
      case 32:
        preset = words == 51866 ? WHISPER_AHEADS_LARGE_V3
          : WHISPER_AHEADS_LARGE_V2;
        break;
      default:
        /* A model that somebody has trained: the upper half of it. */
        preset = WHISPER_AHEADS_N_TOP_MOST;
    }
  return true;
}

Recognition::Recognition(const std::string &modelPath)
  : threads(1), languageConfidence(0), languageIsGiven(false),
    context(NULL)
{
  whisper_context_params parameters = whisper_context_default_params();
  parameters.use_gpu = false;
  /* The times of the words need the attention, which this would hide. */
  parameters.flash_attn = false;
  parameters.dtw_token_timestamps = true;
  if (!alignmentOfModel(modelPath, parameters.dtw_aheads_preset))
    return;
  parameters.dtw_n_top = 2;
  context = whisper_init_from_file_with_params(modelPath.c_str(), parameters);
  if (context != NULL && !whisper_is_multilingual(context))
    {
      language = "en";
      languageConfidence = 1;
      languageIsGiven = true;
    }
}

Recognition::~Recognition()
{
  if (context != NULL)
    whisper_free(context);
}

/* MARK: words */

static bool isContinuation(char c)
{
  return (c & 0xc0) == 0x80;
}

static uint32_t characterAt(const std::string &text, size_t &i)
{
  unsigned char c = text[i++];
  uint32_t value = c < 0x80 ? c : c < 0xe0 ? c & 0x1f : c < 0xf0 ? c & 0x0f
    : c & 0x07;
  while (i < text.size() && isContinuation(text[i]))
    value = value << 6 | (text[i++] & 0x3f);
  return value;
}

static bool isPunctuation(uint32_t c)
{
  if (c < 0x80)
    return !(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'z')
      && !(c >= 'A' && c <= 'Z');
  return (c >= 0xa0 && c <= 0xbf && c != 0xaa && c != 0xb5 && c != 0xba)
    || (c >= 0x2010 && c <= 0x206f) || (c >= 0x3000 && c <= 0x303f)
    || (c >= 0xff00 && c <= 0xff0f) || (c >= 0xff1a && c <= 0xff20)
    || (c >= 0x2669 && c <= 0x266f) || c == 0x061f || c == 0x060c;
}

static bool hasLetters(const std::string &text)
{
  for (size_t i = 0; i < text.size(); )
    if (!isPunctuation(characterAt(text, i)))
      return true;
  return false;
}

/* Whether no character is cut off at the end. */
static bool isComplete(const std::string &text)
{
  size_t i = text.size(), following = 0;
  while (i > 0 && isContinuation(text[i - 1]))
    i--, following++;
  if (i == 0)
    return following == 0;
  unsigned char c = text[i - 1];
  return following == (c < 0x80 ? 0u : c < 0xe0 ? 1u : c < 0xf0 ? 2u : 3u);
}

/* Written without spaces between the words: every character by itself. */
static bool hasSpaces(const std::string &language)
{
  for (const char *without : { "zh", "ja", "th", "lo", "my", "yue" })
    if (language == without)
      return false;
  return true;
}

std::string Segment::text() const
{
  std::string all;
  for (const Word &word : words)
    all += word.text;
  return all;
}

/* A pause that the recognition counted among a word before or after it is
 * taken out: the detector of speech knows better where sound is. */
static void trimToSpeech(std::vector<Segment> &segments,
                         const std::vector<float> &probabilities)
{
  static const float kQuiet = 0.5f;
  static const size_t kSoundOfWord = 5;  /* frames that stay at least */
  std::vector<Stretch> speech = speechStretches(probabilities);
  for (Segment &segment : segments)
    for (Word &word : segment.words)
      {
        const Stretch *best = NULL;
        double most = 0;
        for (const Stretch &stretch : speech)
          {
            double begin = std::max(word.start, stretch.begin * kFrameSeconds);
            double end = std::min(word.end, stretch.end * kFrameSeconds);
            if (end - begin > most)
              {
                most = end - begin;
                best = &stretch;
              }
          }
        if (best == NULL)
          continue;
        word.start = std::max(word.start, best->begin * kFrameSeconds);
        word.end = std::min(word.end, best->end * kFrameSeconds);

        /* A pause too short to divide the sound belongs to the word after it
         * then. The word begins behind the quietest moment of it. */
        size_t first = (size_t)(word.start / kFrameSeconds + 0.5);
        size_t last = std::min(probabilities.size(),
                               (size_t)(word.end / kFrameSeconds + 0.5));
        size_t quietest = first;
        for (size_t i = first; i + kSoundOfWord < last; i++)
          if (probabilities[i] <= probabilities[quietest])
            quietest = i;
        if (quietest > first && probabilities[quietest] < kQuiet)
          word.start = (quietest + 1) * kFrameSeconds;
      }
}

/* The attention sometimes leaps over a word, which then has no time at all.
 * It gets its share, by the letters, of the longer one of its neighbours. */
static void giveTimeToAll(std::vector<Segment> &segments)
{
  static const double kShortest = 0.04;
  std::vector<Word *> words;
  for (Segment &segment : segments)
    for (Word &word : segment.words)
      words.push_back(&word);
  for (size_t i = 0; i < words.size(); i++)
    {
      Word *word = words[i];
      if (word->end - word->start >= kShortest)
        continue;
      Word *before = i > 0 ? words[i - 1] : NULL;
      Word *after = i + 1 < words.size() ? words[i + 1] : NULL;
      /* Only one it touches. */
      if (before != NULL && word->start - before->end > kShortest)
        before = NULL;
      if (after != NULL && after->start - word->end > kShortest)
        after = NULL;
      if (before != NULL && after != NULL)
        {
          if (before->end - before->start >= after->end - after->start)
            after = NULL;
          else
            before = NULL;
        }
      if (before == NULL && after == NULL)
        continue;
      Word *first = before ? before : word, *second = before ? word : after;
      double share = first->text.size()
        / (double)(first->text.size() + second->text.size());
      double middle = first->start + share * (second->end - first->start);
      first->end = second->start = middle;
    }
}

/* "[BLANK_AUDIO]", "(sad music)", "*coughs*": what the recognition writes
 * about sounds is not what somebody has said. */
static bool isRemark(const std::string &text)
{
  size_t begin = text.find_first_not_of(' ');
  size_t end = text.find_last_not_of(" .");
  if (begin == std::string::npos || !hasLetters(text))
    return true;
  char first = text[begin], last = text[end];
  bool enclosed = (first == '[' && last == ']') || (first == '(' && last == ')')
    || (first == '*' && last == '*' && end > begin);
  return enclosed && text.find(first, begin + 1) >= end;
}

/* MARK: recognizing */

struct Rest
{
  const std::vector<float> *probabilities;
};

/* A window of 30 seconds is worked through from its beginning again for the
 * last breath after the last word. That takes as long as all the rest and
 * makes words up, so it is only done when somebody still speaks there. */
static bool goesOn(whisper_context *context, whisper_state *, void *data)
{
  int count = whisper_full_n_segments(context);
  if (count == 0)
    return true;
  const std::vector<float> &p = *((Rest *)data)->probabilities;
  double from = whisper_full_get_segment_t1(context, count - 1) / 100.0;
  size_t speaking = 0;
  for (size_t i = (size_t)(from / kFrameSeconds); i < p.size(); i++)
    if (p[i] >= 0.5)
      speaking++;
  return speaking * kFrameSeconds > 0.3;
}

/* A few words can sound like several languages. */
static const double kSureOfLanguage = 0.6;

bool Recognition::findLanguage(const std::vector<float> &samples)
{
  std::vector<float> each(whisper_lang_max_id() + 1);
  if (whisper_pcm_to_mel(context, samples.data(), (int)samples.size(),
                         threads) != 0)
    return false;
  int found = whisper_lang_auto_detect(context, 0, threads, each.data());
  if (found < 0)
    return false;
  language = whisper_lang_str(found);
  languageConfidence = each[found];
  return true;
}

/* The words of one piece, just as whisper.cpp hears them. remarked: it found
 * sounds that are no words. */
bool Recognition::listen(const std::vector<float> &samples,
                         const std::vector<float> &probabilities,
                         std::vector<Segment> &segments, bool &remarked)
{
  whisper_full_params parameters
    = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
  parameters.n_threads = threads;
  parameters.language = language.c_str();
  parameters.no_context = true;
  parameters.print_progress = false;
  parameters.print_timestamps = false;
  if (!vocabulary.empty())
    {
      parameters.initial_prompt = vocabulary.c_str();
      parameters.carry_initial_prompt = true;
    }
  Rest rest = { &probabilities };
  parameters.encoder_begin_callback = goesOn;
  parameters.encoder_begin_callback_user_data = &rest;
  if (whisper_full(context, parameters, samples.data(),
                   (int)samples.size()) != 0)
    return false;

  double length = samples.size() / (double)kSamplesPerSecond;
  bool spaces = hasSpaces(language);
  double before = 0;
  int count = whisper_full_n_segments(context);
  for (int i = 0; i < count; i++)
    {
      Segment segment;
      int tokens = 0;
      bool open = false;
      double earliest = whisper_full_get_segment_t0(context, i) / 100.0;
      for (int j = 0; j < whisper_full_n_tokens(context, i); j++)
        {
          whisper_token_data token
            = whisper_full_get_token_data(context, i, j);
          if (token.id >= whisper_token_eot(context))
            continue;
          std::string text = whisper_full_get_token_text(context, i, j);
          /* The time of a token is where the attention leaves it. */
          double end = std::min(length, token.t_dtw / 100.0);
          if (end < before)
            end = before;
          bool begins = segment.words.empty()
            || (hasLetters(text) && !open
                && (text[0] == ' ' || !spaces));
          if (begins)
            {
              double start = segment.words.empty() && i == 0
                ? std::max(0.0, std::min(earliest, end)) : before;
              segment.words.push_back({ "", start, end, 0 });
              tokens = 0;
            }
          Word &word = segment.words.back();
          word.text += text;
          word.end = end;
          word.confidence = (word.confidence * tokens + token.p)
            / (tokens + 1);
          tokens++;
          open = !isComplete(word.text);
          before = end;
        }
      if (segment.words.empty())
        continue;
      if (isRemark(segment.text()))
        remarked = true;
      else
        segments.push_back(segment);
    }
  trimToSpeech(segments, probabilities);
  giveTimeToAll(segments);
  return true;
}

/* Speech without words that is longer than this was passed over. */
static const double kLongestHole = 1.5;
/* A word that seems longer covers something that was passed over. */
static const double kLongestWord = 1.5;

/* The first stretch from the time after on where somebody speaks and there
 * are no words. */
static bool findHole(const std::vector<Segment> &segments,
                     const std::vector<float> &probabilities, double after,
                     Stretch &hole)
{
  std::vector<Word> words;
  for (const Segment &segment : segments)
    words.insert(words.end(), segment.words.begin(), segment.words.end());
  double length = probabilities.size() * kFrameSeconds;
  words.push_back({ "", length, length, 0 });
  double begin = 0;
  for (const Word &word : words)
    {
      double from = std::max(begin, after);
      size_t speaking = 0;
      size_t first = (size_t)(from / kFrameSeconds + 0.5);
      size_t last = std::min(probabilities.size(),
                             (size_t)(word.start / kFrameSeconds + 0.5));
      for (size_t i = first; i < last; i++)
        if (probabilities[i] >= 0.5)
          speaking++;
      if (speaking * kFrameSeconds > kLongestHole)
        {
          hole = { first, last };
          return true;
        }
      begin = std::min(word.end, word.start + kLongestWord);
    }
  return false;
}

/* whisper.cpp sometimes writes one sentence and passes over all that follows
 * in a piece, up to 20 seconds. The detector of speech knows of it; by
 * itself the missing part is recognized. */
bool Recognition::recognize(const std::vector<float> &samples,
                            const std::vector<float> &probabilities,
                            std::vector<Segment> &segments)
{
  if (!languageIsGiven && languageConfidence < kSureOfLanguage
      && !findLanguage(samples))
    return false;
  bool remarked = false;
  if (!listen(samples, probabilities, segments, remarked))
    return false;
  Stretch hole;
  double after = 0;
  while (!remarked && findHole(segments, probabilities, after, hole))
    {
      std::vector<float> part(
        samples.begin() + std::min(samples.size(), hole.begin * kFrameSamples),
        samples.begin() + std::min(samples.size(), hole.end * kFrameSamples));
      std::vector<float> speaking(probabilities.begin() + hole.begin,
                                  probabilities.begin() + hole.end);
      std::vector<Segment> found;
      if (!listen(part, speaking, found, remarked))
        return false;
      double offset = hole.begin * kFrameSeconds;
      after = hole.end * kFrameSeconds;
      for (Segment &segment : found)
        for (Word &word : segment.words)
          {
            word.start += offset;
            word.end += offset;
          }
      if (found.empty())
        continue;
      /* What it said last in there; after it there may be another hole. */
      after = found.back().end();

      /* The sentence before the hole may go on after it. */
      std::vector<Segment> all;
      for (const Segment &segment : segments)
        for (const Word &word : segment.words)
          {
            if (!found.empty() && word.start >= offset)
              {
                all.insert(all.end(), found.begin(), found.end());
                found.clear();
                all.push_back(Segment());
              }
            else if (&word == &segment.words.front())
              all.push_back(Segment());
            all.back().words.push_back(word);
          }
      all.insert(all.end(), found.begin(), found.end());
      segments.swap(all);
    }
  return true;
}

/* MARK: sentences */

static bool endsSentence(const std::string &text, const std::string &next)
{
  size_t end = text.find_last_not_of("\"')]}");
  if (end == std::string::npos)
    return false;
  std::string kept = text.substr(0, end + 1);
  for (const char *quote : { "\u201c", "\u201d", "\u00bb", "\u00ab" })
    if (kept.size() > strlen(quote)
        && kept.compare(kept.size() - strlen(quote), std::string::npos,
                        quote) == 0)
      kept.resize(kept.size() - strlen(quote));
  for (const char *mark : { "\u3002", "\uff01", "\uff1f", "?", "!" })
    if (kept.size() >= strlen(mark)
        && kept.compare(kept.size() - strlen(mark), std::string::npos,
                        mark) == 0)
      return true;
  if (kept.empty() || kept.back() != '.')
    return false;

  /* "3.", "z.B." and "Mr." do not end one; a sentence does not begin with a
   * small letter or, more often than not, with a number. */
  kept.erase(kept.find_last_not_of('.') + 1);
  size_t word = kept.find_last_of(" .");
  std::string last = word == std::string::npos ? kept : kept.substr(word + 1);
  bool title = last.size() <= 3 && last[0] >= 'A' && last[0] <= 'Z';
  if (last.size() <= 1 || title
      || last.find_first_not_of("0123456789") == std::string::npos)
    return false;
  size_t begin = next.find_first_not_of(' ');
  char first = begin == std::string::npos ? 0 : next[begin];
  return !(first >= 'a' && first <= 'z') && !(first >= '0' && first <= '9');
}

/* Longer than a breath in the middle of a sentence. */
static const double kPauseBetweenSentences = 1.5;

std::vector<Segment> sentences(const std::vector<Segment> &segments)
{
  std::vector<Segment> result;
  const Word *before = NULL;
  for (const Segment &segment : segments)
    for (const Word &word : segment.words)
      {
        if (before == NULL || endsSentence(before->text, word.text)
            || word.start - before->end > kPauseBetweenSentences)
          result.push_back(Segment());
        result.back().words.push_back(word);
        before = &word;
      }
  return result;
}
