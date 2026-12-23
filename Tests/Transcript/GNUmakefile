# Everything about speech, from what was recognized in a file to the text
# that a film is cut with. With speech=no there is nothing to test.
include $(GNUSTEP_MAKEFILES)/common.make
include ../GNUmakefile.appsources

ifneq ($(speech),no)
TEST_TOOL_NAME = t_Transcript_Speech t_Transcript_Film t_Transcript_Queue \
	t_Transcript_Pane t_Transcript_Texts t_Transcript_Made \
	t_Transcript_Edits t_Transcript_Words t_Transcript_Agent \
	t_Transcript_Preferences t_Transcript_Hour
endif

TRANSCRIPT_MODEL = $(wildcard ../../Model/*.m) ../../Transcript/VESpeech.m \
	../../Transcript/VETranscript.m ../../Transcript/VEProject+Speech.m

t_Transcript_Speech_OBJC_FILES = t_Transcript_Speech.m $(TRANSCRIPT_MODEL)
t_Transcript_Film_OBJC_FILES = t_Transcript_Film.m $(TRANSCRIPT_MODEL)
t_Transcript_Queue_OBJC_FILES = t_Transcript_Queue.m VETestSpeech.m \
	$(APP_SOURCES)
t_Transcript_Texts_OBJC_FILES = t_Transcript_Texts.m
t_Transcript_Made_OBJC_FILES = t_Transcript_Made.m VETestSpeech.m \
	$(TRANSCRIPT_MODEL) ../../Transcript/VESpeechSubtitles.m \
	../../Transcript/VESpeechCuts.m ../../Transcript/VESpeechRecognizer.m

FILM = VETestFilm.m VETestSpeech.m $(APP_SOURCES)
t_Transcript_Pane_OBJC_FILES = t_Transcript_Pane.m $(FILM)
t_Transcript_Agent_OBJC_FILES = t_Transcript_Agent.m $(FILM)
t_Transcript_Preferences_OBJC_FILES = t_Transcript_Preferences.m $(FILM)
t_Transcript_Hour_OBJC_FILES = t_Transcript_Hour.m $(FILM)
t_Transcript_Words_OBJC_FILES = t_Transcript_Words.m $(FILM)
t_Transcript_Edits_OBJC_FILES = t_Transcript_Edits.m $(FILM)

-include GNUmakefile.preamble

include $(GNUSTEP_MAKEFILES)/test-tool.make
