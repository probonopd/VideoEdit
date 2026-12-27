/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEHelpPanel.h"
#import "VEInputEvents.h"
#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VESpeechPreferences.h"
#endif
#if VE_UPLOAD
#import "VELivePanel.h"
#import "VEUploadPreferences.h"
#endif
#import "VEGlossary.h"
#import "AppearanceMetrics.h"

static const CGFloat kWindowWidth = 900.0;
static const CGFloat kWindowHeight = 520.0;
static const CGFloat kContentsWidest = 400.0;
static const CGFloat kSearchHeight = 22.0;
/* Fewer headings than this are seen at once without a list of them. */
static const NSUInteger kFewestContents = 5;

@implementation VEHelpTopic

@synthesize question = _question;
@synthesize answer = _answer;
@synthesize menuPaths = _menuPaths;

/* The text has one %@ for each path, in the same order. */
- (instancetype)initWithQuestion:(NSString *)question
                            text:(NSString *)text
                       menuPaths:(NSArray<NSArray<NSString *> *> *)paths
{
  self = [super init];
  if (self != nil)
    {
      _question = [question copy];
      _menuPaths = [paths copy];
      NSArray<NSString *> *parts = [text componentsSeparatedByString: @"%@"];
      if ([parts count] != [paths count] + 1)
        [NSException raise: NSInternalInconsistencyException
                    format: @"The help on \"%@\" names %lu places, not %lu",
                            question, (unsigned long)([parts count] - 1),
                            (unsigned long)[paths count]];
      NSMutableString *answer =
        [NSMutableString stringWithString: parts.firstObject];
      for (NSUInteger i = 0; i < [paths count]; i++)
        {
          NSString *place = [paths[i] componentsJoinedByString: @" > "];
          /* A label is named without the colon that it ends in. */
          if ([place hasSuffix: @":"])
            place = [place substringToIndex: [place length] - 1];
          [answer appendString: place];
          /* No full stop after the dots of "Export...". */
          NSString *rest = parts[i + 1];
          if ([rest hasPrefix: @"."]
              && ([place hasSuffix: @"..."] || [place hasSuffix: @"\u2026"]))
            rest = [rest substringFromIndex: 1];
          [answer appendString: rest];
        }
      _answer = [answer copy];
    }
  return self;
}

- (void)dealloc
{
  [_question release];
  [_answer release];
  [_menuPaths release];
  [super dealloc];
}

@end

@implementation VEHelpPanel

@synthesize window = _window;
@synthesize textView = _textView;

+ (instancetype)sharedPanel
{
  static VEHelpPanel *shared = nil;
  if (shared == nil)
    shared = [[VEHelpPanel alloc] init];
  return shared;
}

/* The way through a whole film, one line for each step: @[ text, paths ]. */
+ (VEHelpTopic *)firstFilm
{
  NSString *file = _(@"File"), *clip = _(@"Clip");
  NSString *timeline = _(@"Timeline"), *playback = _(@"Playback");
  NSArray *steps = @[
    @[ _(@"1. Import: Choose %@ and open your videos, photos and a piece of "
         @"music. They appear in the library at the left. The files stay "
         @"where they are and are never changed."),
       @[ @[ file, _(@"Import Media...") ] ] ],
    @[ _(@"2. Add: Click a video in the library and %@ under the viewer. "
         @"Where the good part begins click %@, where it ends click %@: "
         @"these are its In Point and Out Point. Click %@, and the part is in "
         @"the film. Every part becomes a clip, a piece of media in the "
         @"timeline at the bottom. Add the other videos in the same way; %@ "
         @"puts one behind the last clip."),
       @[ @[ _(@"Play") ], @[ _(@"Set In") ], @[ _(@"Set Out") ],
          @[ _(@"Add") ], @[ timeline, _(@"Append to Film") ] ] ],
    @[ _(@"3. Trim: Drag the left or right end of a clip in the timeline to "
         @"make it shorter or longer. The clips after it move along, so that "
         @"no gap is left."), @[] ],
    @[ _(@"4. Split: To take something out of the middle of a clip, drag the "
         @"red line, the playhead, to where it begins and choose %@. Do the "
         @"same where it ends. Click the piece in between and choose %@, "
         @"which removes a clip and closes the gap."),
       @[ @[ clip, _(@"Split at Playhead") ],
          @[ clip, _(@"Ripple Delete") ] ] ],
    @[ _(@"5. Speed: Click a clip that takes too long and choose %@. It plays "
         @"twice as fast and takes half the time; a yellow badge on the clip "
         @"says so."),
       @[ @[ clip, _(@"Speed"), _(@"Fast 2x") ] ] ],
    @[ _(@"6. Transition: Instead of a hard cut, one clip can lead into the "
         @"next. Put the playhead near a cut, choose %@, click %@, in which "
         @"one picture melts into the other, and then %@."),
       @[ @[ clip, _(@"Transition"), _(@"Add Transition...") ],
          @[ _(@"Cross Dissolve") ], @[ _(@"Apply") ] ] ],
    @[ _(@"7. Title: Choose %@ and then %@. Type the words and click %@. "
         @"The title lies over the picture, on the title track."),
       @[ @[ playback, _(@"Go to Start") ], @[ timeline, _(@"Add Title") ],
          @[ _(@"Add Title") ] ] ],
    @[ _(@"8. Music: Choose %@, click the music in the library and click %@. "
         @"It goes onto an audio track below the pictures. If it is longer "
         @"than the film, click it there and choose %@."),
       @[ @[ playback, _(@"Go to Start") ], @[ _(@"Add") ],
          @[ clip, _(@"End with Film") ] ] ],
    @[ _(@"9. Audio Ducking: If somebody speaks in the film, click the clip "
         @"with the voice and switch on %@ in the inspector at the right. "
         @"The music is then quieter as long as that clip lasts."),
       @[ @[ _(@"Audio Ducking") ] ] ],
    @[ _(@"10. Export: %@ keeps the project, so that you can go on working on "
         @"it. To get a video file that others can watch, choose %@. Say "
         @"beside %@ what the film is for and click %@. Whatever goes wrong "
         @"on the way, %@ takes it back."),
       @[ @[ file, _(@"Save") ], @[ file, _(@"Export...") ],
          @[ _(@"Make It For:") ], @[ _(@"Export") ],
          @[ _(@"Edit"), _(@"Undo") ] ] ]
  ];
  return [self topicWithQuestion: _(@"Your first film in ten minutes")
                           steps: steps];
}

/* From the recording to the finished demonstration, step by step. */
+ (VEHelpTopic *)demonstration
{
  NSString *file = _(@"File"), *clip = _(@"Clip");
  NSString *playback = _(@"Playback");
  NSString *recording = _(@"Screen Recording");
  NSArray *steps = @[
    @[ _(@"1. Choose what to show: Choose %@. Beside %@ choose %@ for "
         @"everything you see, %@ for a single program or %@ for a part "
         @"of the screen. You click the window or draw the area when the "
         @"recording starts."),
       @[ @[ file, _(@"Record...") ], @[ _(@"Record:") ],
          @[ _(@"Entire Screen") ], @[ _(@"Window") ], @[ _(@"Area") ] ] ],
    @[ _(@"2. Microphone: If you want to speak while you show it, choose "
         @"your microphone beside %@ and say something. The bar beside "
         @"%@ should reach the yellow part and stay out of the red, "
         @"where the sound is distorted (clipping). With %@ your voice "
         @"is made clear after the recording: less noise and an even "
         @"level. Switch on %@ to record what the computer plays as "
         @"well. Each gets an audio track of its own."),
       @[ @[ _(@"Microphone:") ], @[ _(@"Level:") ],
          @[ _(@"Enhance Voice") ], @[ _(@"Computer Sound") ] ] ],
    @[ _(@"3. Clicks and keys: With %@ a ring appears where the mouse is "
         @"clicked. With %@ shortcuts such as Command-S appear as "
         @"captions. Other typing is never recorded as keys and gets no "
         @"caption, but whatever a program shows on the screen while you "
         @"type is in the picture. The captions are on a title track of "
         @"their own."),
       @[ @[ _(@"Clicks") ], @[ _(@"Keys") ] ] ],
    @[ _(@"4. Record: Click %@. After the countdown show what you want "
         @"to show. The line above the button names the two shortcuts: "
         @"one stops the recording, the other pauses it, for what should "
         @"not be in the film. Beside a window or an area there are also "
         @"%@ and %@ to click. Other shortcuts can be set in %@, beside "
         @"%@ and %@. The recording then is in the film and can be "
         @"played."),
       @[ @[ _(@"Start Recording") ], @[ _(@"Pause") ], @[ _(@"Stop") ],
          @[ @"VideoEdit", _(@"Preferences...") ],
          @[ _(@"Stop Recording:") ], @[ _(@"Pause Recording:") ] ] ],
    @[ _(@"5. Voice-Over: You can also speak afterwards. Choose %@ and "
         @"then %@. The film plays while you speak, without its sound; "
         @"with headphones you can switch on %@. %@ is offered here, "
         @"too. Click %@ at the end."),
       @[ @[ playback, _(@"Go to Start") ],
          @[ file, _(@"Record Voice-Over...") ], @[ _(@"Hear the Film") ],
          @[ _(@"Enhance Voice") ], @[ _(@"Stop Recording") ] ] ],
    @[ _(@"6. Enhance Voice: If you did not switch it on for the "
         @"recording, click the recorded voice in the timeline and "
         @"choose %@. It takes out noise and brings quiet and loud words "
         @"closer together. Choose it again to hear the difference."),
       @[ @[ clip, _(@"Volume"), _(@"Enhance Voice") ] ] ],
    @[ _(@"7. Zoom: Small buttons are hard to see in a film. Click the "
         @"screen recording in the timeline; %@ lists the places where you "
         @"clicked and enlarges those with a check mark. For any other place "
         @"put the playhead where the zoom should begin, choose %@ and draw a "
         @"rectangle in the viewer. %@ takes out the zoom at the playhead."),
       @[ @[ clip, recording, _(@"Zoom to Clicks...") ], @[ clip, recording, _(@"Zoom to Area...") ],
          @[ clip, recording, _(@"Remove Zoom") ] ] ],
    @[ _(@"8. Waiting: Click the screen recording and choose %@. It "
         @"lists the places where nothing happens and nobody speaks. "
         @"Click a line to see the place, remove the check mark from "
         @"what should stay, and choose whether the rest is cut out or "
         @"played eight times as fast."),
       @[ @[ clip, recording, _(@"Shorten Waiting...") ] ] ],
    @[ _(@"9. Something private: Put the playhead where it can be seen, "
         @"choose %@ and draw a rectangle around it. A mosaic covers it "
         @"for the whole clip; %@ covers it only from there on. The "
         @"recording in your Movies folder is not changed and still "
         @"shows it."),
       @[ @[ clip, recording, _(@"Hide Area...") ],
          @[ clip, recording, _(@"Hide Area from Playhead...") ] ] ],
    @[ _(@"10. Export: Choose %@. Beside %@ there should be %@; it is "
         @"proposed when most of the film is one. The picture keeps its "
         @"size, so that small text stays sharp. Click %@."),
       @[ @[ file, _(@"Export...") ], @[ _(@"Make It For:") ],
          @[ _(@"Screen Recording") ], @[ _(@"Export") ] ] ]
  ];
  return [self topicWithQuestion: _(@"Show software on the screen")
                           steps: steps];
}

/* What an AI application can do here, and what it learns. */
+ (VEHelpTopic *)assistant
{
  NSArray *steps = @[
    @[ _(@"1. What it is: There is no AI in VideoEdit. An AI "
         @"application that you use already can read the film that is "
         @"open and change it, while you watch. It has to be one that "
         @"works with MCP servers, which is how such applications reach "
         @"other programs."),
       @[] ],
    @[ _(@"2. Switch it on: Choose %@ and switch on %@."),
       @[ @[ @"VideoEdit", _(@"Preferences...") ],
          @[ _(@"Allow AI Agent Control") ] ] ],
    @[ _(@"3. Connect: Click %@ there. It shows what your AI "
         @"application needs and what to do with it, and %@ says "
         @"whether it works."),
       @[ @[ _(@"Connect an Assistant...") ],
          @[ _(@"Test Connection") ] ] ],
    @[ _(@"4. What leaves the computer: When the AI is a service on "
         @"the Internet, its provider receives what the assistant "
         @"reads: names of files and where they are, also those of "
         @"other projects that are open, titles, "
         @"subtitles, the times of all clips, and a description in "
         @"words of what happens in the pictures and the sound, such "
         @"as cuts, silence, windows that open, that something is "
         @"typed but not what, clicks and shortcuts. It gets pictures "
         @"of the film only if you switch on %@. VideoEdit does not "
         @"hand out your video and sound files."),
       @[ @[ _(@"Allow Pictures of the Film") ] ] ],
    @[ _(@"5. Ask: Say what you want in your own words, for example: "
         @"Shorten the places in this screen recording where nothing "
         @"happens. Zoom in where something is clicked. Write a title "
         @"with my name at the beginning. Make the music quieter while "
         @"somebody speaks. Export the film for the web. An assistant "
         @"makes mistakes, so watch the result before you pass it on."),
       @[] ],
    @[ _(@"6. Undo: Below the picture you read what was changed. The "
         @"assistant can carry out several changes in one step, and may "
         @"need several steps for one wish. %@ takes back one step at a "
         @"time. What takes longer, such as an export, has a Cancel "
         @"button there."),
       @[ @[ _(@"Edit"), _(@"Undo") ] ] ],
    @[ _(@"7. Limits: Undo does not take back files. An assistant can "
         @"save the project to its file, write new files and import "
         @"media, but not replace or delete other files, start a "
         @"recording or quit. Before it uses files from a folder that is "
         @"new to it, to import them or to open a project, you are asked "
         @"below the picture. "
         @"Switch off %@ to end the connection at once."),
       @[ @[ _(@"Allow AI Agent Control") ] ] ]
  ];
  return [self topicWithQuestion: _(@"Working with an AI assistant")
                           steps: steps];
}

+ (VEHelpTopic *)topicWithQuestion:(NSString *)question
                             steps:(NSArray *)steps
{
  NSMutableArray<NSString *> *texts = [NSMutableArray array];
  NSMutableArray *paths = [NSMutableArray array];
  for (NSArray *step in steps)
    {
      [texts addObject: step[0]];
      [paths addObjectsFromArray: step[1]];
    }
  return [[[VEHelpTopic alloc]
    initWithQuestion: question
                text: [texts componentsJoinedByString: @"\n"]
           menuPaths: paths] autorelease];
}

+ (NSArray<VEHelpTopic *> *)topics
{
  NSString *file = _(@"File"), *edit = _(@"Edit"), *clip = _(@"Clip");
  NSString *timeline = _(@"Timeline");
  NSString *speed = _(@"Speed"), *volume = _(@"Volume");
  NSString *transition = _(@"Transition"), *turn = _(@"Rotate and Flip");
  NSString *effects = _(@"Effects"), *playback = _(@"Playback");
  NSArray *table = @[
    @[ _(@"Put pictures and sound into my film"),
       _(@"Choose %@ and pick the files. Click one of them in the library, "
         @"then click %@ under the viewer. Pictures go to the cut nearest to "
         @"the playhead, or to the end; music goes onto its own track. %@ "
         @"cuts the clip at the playhead in two and puts the pictures "
         @"there. %@ always adds at the end."),
       @[ @[ file, _(@"Import Media...") ], @[ _(@"Add") ],
          @[ timeline, _(@"Insert at Playhead") ],
          @[ timeline, _(@"Append to Film") ] ] ],
    @[ _(@"Put the clips into another order"),
       _(@"Drag a clip of the storyline, the main track of the film, between "
         @"two others. They make room for it, and nothing is overwritten."),
       @[] ],
    @[ _(@"Make a slide show with music"),
       _(@"Import the photos and the music. Click the first photo in the "
         @"library, hold Shift and click the last, then choose %@. Select the "
         @"photos in the timeline the same way: %@ says how long each is "
         @"seen, and %@ in the inspector lets them move, for example with %@. "
         @"For a transition between all of them choose %@ and switch on %@."),
       @[ @[ timeline, _(@"Append to Film") ], @[ clip, _(@"Duration...") ],
          @[ _(@"Motion:") ], @[ _(@"Pan and Zoom") ],
          @[ clip, transition, _(@"Add Transition...") ],
          @[ _(@"At all cuts of the film") ] ] ],
    @[ _(@"Change how long photos and titles are seen"),
       _(@"Click the photo or title; hold Shift to select several. Choose %@ "
         @"and type the seconds."),
       @[ @[ clip, _(@"Duration...") ] ] ],
    @[ _(@"Cut something out of the middle of a clip"),
       _(@"Put the playhead where the part begins and choose %@. Do the same "
         @"where it ends. Click the part in between and choose %@; the rest "
         @"moves together."),
       @[ @[ clip, _(@"Split at Playhead") ],
          @[ clip, _(@"Ripple Delete") ] ] ],
    @[ _(@"Cut something out of all tracks"),
       _(@"Put the playhead where the part begins and press I, then where it "
         @"ends and press O. The range is blue in the timeline. Choose %@ to "
         @"take it out of the pictures, the sound, the titles and the "
         @"subtitles together and close the gap, or %@ to leave the gap for "
         @"something else."),
       @[ @[ timeline, _(@"Ripple Delete Range") ],
          @[ timeline, _(@"Lift Range") ] ] ],
    @[ _(@"Trim a clip"),
       _(@"Drag its left or right end in the timeline. Or click the clip, put "
         @"the playhead where it should begin or end and choose %@ or %@."),
       @[ @[ clip, _(@"Trim Start to Playhead") ],
          @[ clip, _(@"Trim End to Playhead") ] ] ],
    @[ _(@"Change the speed of a clip"),
       _(@"Click the clip; hold Shift to select several. Choose %@ or another "
         @"speed. With %@ you can type any speed, or how long the clip should "
         @"take. The clips after it move along. A clip with a changed speed "
         @"shows it in a yellow badge; click the badge to change it again."),
       @[ @[ clip, speed, _(@"Fast 2x") ],
          @[ clip, speed, _(@"Custom...") ] ] ],
    @[ _(@"Play a clip backwards"),
       _(@"Click the clip and choose %@. Choose it again to play the clip "
         @"forwards."),
       @[ @[ clip, speed, _(@"Reverse") ] ] ],
    @[ _(@"Hold a picture still for a moment"),
       _(@"Put the playhead on the picture and choose %@."),
       @[ @[ clip, _(@"Add Freeze Frame") ] ] ],
    @[ _(@"Make a clip quieter, louder or silent"),
       _(@"Click the clip and choose %@, %@ or %@. %@ takes it all back."),
       @[ @[ clip, volume, _(@"Quiet 50%") ],
          @[ clip, volume, _(@"Loud 200%") ],
          @[ clip, volume, _(@"Mute") ],
          @[ clip, volume, _(@"Reset Volume") ] ] ],
    @[ _(@"Make the music quieter while somebody speaks"),
       _(@"Click the clip with the voice, not the music, and switch on %@ in "
         @"the inspector. Ducking lowers the music and all other sound as "
         @"long as that clip lasts and lets it come back afterwards."),
       @[ @[ _(@"Audio Ducking") ] ] ],
    @[ _(@"Make a spoken recording clear"),
       _(@"Click the clip and choose %@. Noise becomes quieter, and quiet and "
         @"loud words come closer together. The clip plays that way as soon as "
         @"it is prepared; choosing it again lets you hear the difference. The "
         @"inspector has the strength and the single steps."),
       @[ @[ clip, volume, _(@"Enhance Voice") ] ] ],
    @[ _(@"Even out clips that are not equally loud"),
       _(@"Select the clips and choose %@. Normalizing measures how loud each "
         @"of them sounds and brings them all to the same level."),
       @[ @[ clip, volume, _(@"Normalize Loudness") ] ] ],
    @[ _(@"Let the sound come in or end softly"),
       _(@"Click the clip or the music and choose %@ or %@."),
       @[ @[ clip, volume, _(@"Audio Fade In") ],
          @[ clip, volume, _(@"Audio Fade Out") ] ] ],
    @[ _(@"Let the music stop when the film does"),
       _(@"Click the music and choose %@. It is cut off after the last "
         @"picture and fades out."),
       @[ @[ clip, _(@"End with Film") ] ] ],
    @[ _(@"Begin or end the film in black"),
       _(@"Click the first clip and choose %@. Click the last clip and choose "
         @"%@."),
       @[ @[ clip, transition, _(@"Video Fade In") ],
          @[ clip, transition, _(@"Video Fade Out") ] ] ],
    @[ _(@"Blend one clip into the next"),
       _(@"Put the playhead near the cut and choose %@. The window says "
         @"between which clips the transition goes, and can add it at all "
         @"cuts of the film. With several clips selected it goes to every "
         @"cut between them. %@ makes the cuts at a selected clip plain "
         @"again."),
       @[ @[ clip, transition, _(@"Add Transition...") ],
          @[ clip, transition, _(@"Remove Transitions") ] ] ],
    @[ _(@"Write a title over the picture"),
       _(@"Put the playhead where the title should appear and choose %@. To "
         @"change the words later, click the title and choose %@."),
       @[ @[ timeline, _(@"Add Title") ],
          @[ clip, _(@"Edit Title...") ] ] ],
    @[ _(@"Show who is speaking, or who took part"),
       _(@"Choose %@. Beside %@ there is %@, the name of a person at the lower "
         @"edge, and %@, lines that move up through the picture at the end of "
         @"a film."),
       @[ @[ timeline, _(@"Add Title") ], @[ _(@"Style:") ],
          @[ _(@"Lower Third") ], @[ _(@"Credit Roll") ] ] ],
    @[ _(@"Show other pictures while the sound goes on"),
       _(@"Drag the video or photo from the library onto the track V2, above "
         @"the storyline. It covers the picture there while the sound of the "
         @"storyline goes on; this is called a cutaway. %@ silences its own "
         @"sound. With a smaller number beside %@ in the inspector it becomes "
         @"a picture in picture."),
       @[ @[ clip, volume, _(@"Mute") ], @[ _(@"Scale:") ] ] ],
    @[ _(@"Turn a picture that lies on its side"),
       _(@"Click the clip and choose %@ or %@."),
       @[ @[ clip, turn, _(@"Rotate Right") ],
          @[ clip, turn, _(@"Rotate Left") ] ] ],
    @[ _(@"Change colors or the look of a clip"),
       _(@"Click the clip and choose an effect below %@. Its sliders are in "
         @"the inspector at the right. %@ gives the clip its first look back."),
       @[ @[ clip, _(@"Effects") ],
          @[ clip, _(@"Effects"), _(@"Remove All Effects") ] ] ],
    @[ _(@"Brighten a clip, or cut off its edges"),
       _(@"Click the clip and choose %@ or %@. The inspector then has the "
         @"sliders for it."),
       @[ @[ clip, effects, _(@"Color"), _(@"Brightness") ],
          @[ clip, effects, _(@"Transform"), _(@"Crop") ] ] ],
    @[ _(@"Make two shots look alike"),
       _(@"Put the better shot first, click the one after it and choose %@. "
         @"If white looks orange or blue, put the playhead over the clip, "
         @"choose %@ and draw a rectangle on something white or gray. Both "
         @"add an effect whose numbers you can change in the inspector."),
       @[ @[ clip, effects, _(@"Match Color to Previous Clip") ],
          @[ clip, effects, _(@"White Balance...") ] ] ],
    @[ _(@"Make an upright or square film"),
       _(@"Click an empty place in the timeline and choose %@ in the "
         @"inspector. A clip of another shape gets black bars; click it and "
         @"choose %@ to fill the frame and cut off what does not fit."),
       @[ @[ _(@"Frame Size:") ],
          @[ clip, _(@"Spatial Conform"), _(@"Fill (Crop)") ] ] ],
    @[ _(@"Calm a shaky shot"),
       _(@"Click the clip and switch on %@ in the inspector. Stabilization "
         @"evens out the movements of a camera that was held in the hand."),
       @[ @[ _(@"Stabilization") ] ] ],
    @[ _(@"Use another file in the place of a clip"),
       _(@"Click the clip and choose %@. The clip keeps its place and its "
         @"effects."),
       @[ @[ clip, _(@"Replace Media...") ] ] ],
    @[ _(@"Speak over the film"),
       _(@"Put the playhead where the voice should begin and choose %@. The "
         @"recording goes onto a sound track there."),
       @[ @[ file, _(@"Record Voice-Over...") ] ] ],
    @[ _(@"Record a voice, the screen or a camera"),
       _(@"Choose %@ and what to record. The recording goes into the film at "
         @"the playhead and joins the library."),
       @[ @[ file, _(@"Record...") ] ] ],
    @[ _(@"Take a change back"),
       _(@"Choose %@, as often as needed. Every change can be undone."),
       @[ @[ edit, _(@"Undo") ] ] ],
    @[ _(@"Save the film as a video file"),
       _(@"Choose %@, say what the film is for and where the file should go. "
         @"%@ saves the project, which you can go on working on; it is not a "
         @"film others can watch."),
       @[ @[ file, _(@"Export...") ], @[ file, _(@"Save") ] ] ],
    @[ _(@"Export for a phone, a web page or a mail"),
       _(@"Choose %@. Beside %@ there is a choice for each, with a line that "
         @"explains it: %@ fills a phone that is held upright, %@ keeps the "
         @"file small, %@ leaves out the pictures. %@ shows the technical "
         @"side: the container, the codec and the bitrate."),
       @[ @[ file, _(@"Export...") ], @[ _(@"Make It For:") ],
          @[ _(@"Vertical Video 9:16") ], @[ _(@"Small Enough to Mail") ],
          @[ _(@"Audio Only") ], @[ _(@"More Settings") ] ] ],
    @[ _(@"Give the film chapters or a watermark"),
       _(@"For chapters put the playhead where one begins, choose %@ and "
         @"type its name. In the export window %@ shows %@, which is on for "
         @"markers with names. Under %@ there you can switch on %@, a text or "
         @"logo over the whole film."),
       @[ @[ timeline, _(@"Add Marker") ], @[ _(@"More Settings") ],
          @[ _(@"Include Chapter Markers") ], @[ _(@"Watermark") ],
          @[ _(@"Add Watermark") ] ] ],
    @[ _(@"Add subtitles"),
       _(@"Choose %@ and write them, or %@ to read a file that has them."),
       @[ @[ _(@"Window"), _(@"Subtitles") ],
          @[ file, _(@"Import Subtitles...") ] ] ],
    @[ _(@"Find a file that has been moved"),
       _(@"The project only knows where its files are. When some are missing, "
         @"choose %@ and show where they are now."),
       @[ @[ clip, _(@"Locate Missing Media...") ] ] ],
    @[ _(@"Get my work back after a crash"),
       _(@"Start VideoEdit again. It asks whether to recover the unsaved "
         @"changes, which it writes down a few seconds after each of them."),
       @[] ],
    @[ _(@"Take a project to another computer"),
       _(@"Save the project, then choose %@. The archive holds the project "
         @"and all files it uses."),
       @[ @[ file, _(@"Archive Project...") ] ] ],
    @[ _(@"Work faster"),
       _(@"Space plays and stops. %@ and %@ jump from cut to cut. All keys "
         @"are in %@, and %@ explains the words of the trade."),
       @[ @[ playback, _(@"Previous Edit") ], @[ playback, _(@"Next Edit") ],
          @[ _(@"Help"), _(@"Keyboard Shortcuts") ],
          @[ _(@"Help"), _(@"Glossary") ] ] ]
  ];

  NSMutableArray<VEHelpTopic *> *topics =
    [NSMutableArray arrayWithObjects: [self firstFilm],
                                      [self demonstration], nil];
  for (NSArray *entry in table)
    {
      VEHelpTopic *topic = [[VEHelpTopic alloc] initWithQuestion: entry[0]
                                                            text: entry[1]
                                                       menuPaths: entry[2]];
      [topics addObject: topic];
      [topic release];
    }
#if VE_SPEECH
  [topics addObject: [VESpeechPreferences helpTopic]];
#endif
#if VE_UPLOAD
  [topics addObject: [VEUploadPreferences helpTopic]];
  [topics addObject: [VELivePanel helpTopic]];
#endif
  [topics addObject: [self assistant]];
  return topics;
}

#pragma mark - Keys

+ (NSString *)nameOfKey:(NSString *)key
{
  NSDictionary *names = @{
    @(NSHomeFunctionKey): _(@"Home"), @(NSEndFunctionKey): _(@"End"),
    @(NSUpArrowFunctionKey): _(@"Up Arrow"),
    @(NSDownArrowFunctionKey): _(@"Down Arrow"),
    @(NSLeftArrowFunctionKey): _(@"Left Arrow"),
    @(NSRightArrowFunctionKey): _(@"Right Arrow"),
    @((unichar)'\b'): _(@"Backspace")
  };
  NSString *name = names[@([key characterAtIndex: 0])];
  return name != nil ? name : [key uppercaseString];
}

+ (void)addShortcutsInMenu:(NSMenu *)menu
                    toList:(NSMutableArray<NSArray<NSString *> *> *)list
{
  for (NSMenuItem *item in [menu itemArray])
    {
      if ([item submenu] != nil)
        [self addShortcutsInMenu: [item submenu] toList: list];
      NSString *key = [item keyEquivalent];
      if ([key length] == 0)
        continue;
      /* AppKit takes an upper case letter for the key with Shift held. */
      BOOL shift = ([item keyEquivalentModifierMask] & NSShiftKeyMask) != 0
                   || ![key isEqualToString: [key lowercaseString]];
      [list addObject: @[
        [[VEInputEvent notationForKey: @"" modifiers: VEKeyModifierCommand
                          | (shift ? VEKeyModifierShift : 0)]
          stringByAppendingString: [self nameOfKey: key]],
        [item title] ]];
    }
}

+ (NSArray<NSArray<NSString *> *> *)shortcutsInMenu:(NSMenu *)mainMenu
{
  NSMutableArray<NSArray<NSString *> *> *list = [NSMutableArray array];
  [self addShortcutsInMenu: mainMenu toList: list];
  return list;
}

/* What -[VETimelineView keyDown:] takes; no menu can show these. */
+ (NSArray<NSArray<NSString *> *> *)timelineShortcuts
{
  return @[
    @[ _(@"Space"), _(@"Play/Pause") ],
    @[ @"J", _(@"Play backward") ],
    @[ @"K", _(@"Stop") ],
    @[ @"L", _(@"Play") ],
    @[ @"S", _(@"Split at Playhead") ],
    @[ @"[", _(@"Trim Start to Playhead") ],
    @[ @"]", _(@"Trim End to Playhead") ],
    @[ @",", _(@"Nudge Left") ],
    @[ @".", _(@"Nudge Right") ],
    @[ @"D", _(@"Duplicate") ],
    @[ _(@"Delete"), _(@"Delete") ],
    @[ @"M", _(@"Add Marker") ],
    @[ @"I", _(@"Mark In") ],
    @[ @"O", _(@"Mark Out") ],
    @[ @"N", _(@"Snapping") ],
    @[ _(@"Left Arrow"), _(@"Previous Frame") ],
    @[ _(@"Right Arrow"), _(@"Next Frame") ],
    @[ _(@"Shift and Left or Right Arrow"), _(@"Move by one second") ],
    @[ _(@"Up Arrow"), _(@"Previous Edit") ],
    @[ _(@"Down Arrow"), _(@"Next Edit") ],
    @[ _(@"Alt and Left or Right Arrow"), _(@"Select the clip beside") ],
    @[ _(@"1 to 9"), _(@"Cut to Angle") ],
    @[ _(@"+ and -"), _(@"Zoom the timeline") ]
  ];
}

#pragma mark - Window

- (void)build
{
  _window = [[NSWindow alloc]
    initWithContentRect: NSMakeRect(0, 0, kWindowWidth, kWindowHeight)
              styleMask: (NSTitledWindowMask | NSClosableWindowMask
                          | NSResizableWindowMask)
                backing: NSBackingStoreBuffered
                  defer: YES];
  [_window setReleasedWhenClosed: NO];
  [_window setMinSize: NSMakeSize(360, 240)];

  NSView *content = [_window contentView];
  _contentsView = [[NSTableView alloc] initWithFrame: NSZeroRect];
  NSTableColumn *column =
    [[[NSTableColumn alloc] initWithIdentifier: @"heading"] autorelease];
  [column setEditable: NO];
  [[column dataCell] setFont: METRICS_FONT_SYSTEM_REGULAR_13];
  [[column dataCell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [_contentsView addTableColumn: column];
  [_contentsView setHeaderView: nil];
  [_contentsView setCornerView: nil];
  [_contentsView setDataSource: self];
  [_contentsView setDelegate: self];
  _searchField = [[NSSearchField alloc] initWithFrame:
    NSMakeRect(0, 0, 100, kSearchHeight)];
  [_searchField setToolTip:
    _(@"Type a word and press Return to go to the next place where it is")];
  [_searchField setTarget: self];
  [_searchField setAction: @selector(findNext:)];
  [[_searchField cell] setSendsWholeSearchString: YES];
  [_searchField setAutoresizingMask: NSViewMinYMargin];
  [content addSubview: _searchField];

  NSScrollView *contents =
    [[NSScrollView alloc] initWithFrame: [content bounds]];
  [contents setHasVerticalScroller: YES];
  [contents setAutoresizingMask: NSViewHeightSizable];
  [contents setDocumentView: _contentsView];
  [contents setToolTip: _(@"Click a topic to go to it")];
  [content addSubview: contents];
  [contents release];

  NSScrollView *scroll =
    [[NSScrollView alloc] initWithFrame: [content bounds]];
  [scroll setHasVerticalScroller: YES];
  [scroll setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  NSSize size = [scroll contentSize];
  _textView = [[NSTextView alloc]
    initWithFrame: NSMakeRect(0, 0, size.width, size.height)];
  [_textView setEditable: NO];
  [_textView setTextContainerInset: NSMakeSize(METRICS_SPACE_16,
                                               METRICS_SPACE_16)];
  [_textView setMinSize: NSMakeSize(0, size.height)];
  [_textView setMaxSize: NSMakeSize(1e7, 1e7)];
  [_textView setHorizontallyResizable: NO];
  [_textView setVerticallyResizable: YES];
  [_textView setAutoresizingMask: NSViewWidthSizable];
  [[_textView textContainer] setWidthTracksTextView: YES];
  [scroll setDocumentView: _textView];
  [content addSubview: scroll];
  [scroll release];
  [_window center];
}

/* The list is as wide as its longest heading, the text takes the rest. */
- (void)layOutContents
{
  CGFloat widest = 0.0;
  NSDictionary *font = @{ NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13 };
  for (NSArray *heading in _headings)
    widest = MAX(widest, [heading[0] sizeWithAttributes: font].width);
  widest = MIN(kContentsWidest, ceil(widest) + METRICS_SPACE_16
                                + [NSScroller scrollerWidth]);
  if ([_headings count] < kFewestContents)
    widest = 0.0;
  NSRect all = [[_window contentView] bounds], list, text;
  NSDivideRect(all, &list, &text, widest, NSMinXEdge);
  [[_contentsView enclosingScrollView] setHidden: widest == 0.0];
  [_searchField setHidden: widest == 0.0];
  NSRect search;
  NSDivideRect(list, &search, &list, kSearchHeight + 2.0 * METRICS_SPACE_8,
               NSMaxYEdge);
  [_searchField setFrame: NSInsetRect(search, METRICS_SPACE_8,
                                      METRICS_SPACE_8)];
  [[_contentsView enclosingScrollView] setFrame: list];
  [[_textView enclosingScrollView] setFrame: text];
  NSTableColumn *column = [_contentsView tableColumns][0];
  if (widest > 0.0)
    [column setWidth: widest - [NSScroller scrollerWidth]
                      - [_contentsView intercellSpacing].width];
}

- (void)showText:(NSAttributedString *)text
        headings:(NSArray<NSArray *> *)headings
           title:(NSString *)title
{
  if (_window == nil)
    [self build];
  [_window setTitle: title];
  [_contentsView deselectAll: nil];
  [_headings release];
  _headings = [headings copy];
  [_contentsView reloadData];
  [self layOutContents];
  [[_textView textStorage] setAttributedString: text];
  /* Grown at once: the list may be clicked before the text was drawn. */
  [[_textView layoutManager]
    ensureLayoutForTextContainer: [_textView textContainer]];
  [_textView sizeToFit];
  [_textView setSelectedRange: NSMakeRange(0, 0)];
  [_searchField setStringValue: @""];
  /* Shows where in the text one is. */
  if ([_headings count] >= kFewestContents)
    [_contentsView selectRowIndexes: [NSIndexSet indexSetWithIndex: 0]
               byExtendingSelection: NO];
  [_contentsView scrollRowToVisible: 0];
  [_textView scrollPoint: NSZeroPoint];
  [_window makeKeyAndOrderFront: nil];
}

/* The next place after the one that is selected, from the top again after the
 * last one. */
- (void)findNext:(id)sender
{
  (void)sender;
  NSString *word = [_searchField stringValue], *text = [_textView string];
  if ([word length] == 0)
    return;
  NSUInteger from = NSMaxRange([_textView selectedRange]);
  NSRange found = [text rangeOfString: word options: NSCaseInsensitiveSearch
                                range: NSMakeRange(from, [text length] - from)];
  if (found.location == NSNotFound)
    found = [text rangeOfString: word options: NSCaseInsensitiveSearch];
  if (found.location == NSNotFound)
    {
      NSBeep();
      return;
    }
  [_textView setSelectedRange: found];
  [_textView scrollRangeToVisible: found];
}

#pragma mark - List of contents

- (NSInteger)numberOfRowsInTableView:(NSTableView *)tableView
{
  (void)tableView;
  return [_headings count];
}

- (id)tableView:(NSTableView *)tableView
  objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
  (void)tableView;
  (void)column;
  return _headings[row][0];
}

- (void)tableViewSelectionDidChange:(NSNotification *)notification
{
  (void)notification;
  NSInteger row = [_contentsView selectedRow];
  if (row < 0)
    return;
  NSLayoutManager *layout = [_textView layoutManager];
  NSRange glyph = [layout
    glyphRangeForCharacterRange: NSMakeRange([_headings[row][1]
                                               unsignedIntegerValue], 1)
           actualCharacterRange: NULL];
  NSRect line = [layout lineFragmentRectForGlyphAtIndex: glyph.location
                                         effectiveRange: NULL];
  [_textView scrollPoint: NSMakePoint(0.0,
    NSMinY(line) + [_textView textContainerOrigin].y - METRICS_SPACE_8)];
}

#pragma mark - Texts

static void Append(NSMutableAttributedString *text, NSString *string,
                   NSFont *font, NSParagraphStyle *style)
{
  NSAttributedString *part = [[NSAttributedString alloc]
    initWithString: string
        attributes: @{ NSFontAttributeName: font,
                       NSParagraphStyleAttributeName: style }];
  [text appendAttributedString: part];
  [part release];
}

static void AppendHeading(NSMutableAttributedString *text,
                          NSMutableArray<NSArray *> *headings,
                          NSString *heading, NSParagraphStyle *style)
{
  [headings addObject: @[ heading, @([text length]) ]];
  Append(text, [heading stringByAppendingString: @"\n"],
         METRICS_FONT_SYSTEM_BOLD_13, style);
}

- (void)showGuide
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setParagraphSpacing: METRICS_SPACE_12];
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  NSMutableArray<NSArray *> *headings = [NSMutableArray array];
  for (VEHelpTopic *topic in [VEHelpPanel topics])
    {
      AppendHeading(text, headings, topic.question,
                    [NSParagraphStyle defaultParagraphStyle]);
      Append(text, [topic.answer stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_REGULAR_13, style);
    }
  [self showText: text headings: headings title: _(@"How Do I...")];
  [text release];
  [style release];
}

- (void)showGuideAt:(NSString *)question
{
  [self showGuide];
  for (NSUInteger row = 0; row < [_headings count]; row++)
    {
      if ([_headings[row][0] isEqualToString: question])
        {
          [_contentsView selectRowIndexes: [NSIndexSet indexSetWithIndex: row]
                     byExtendingSelection: NO];
          [_contentsView scrollRowToVisible: row];
        }
    }
}

- (void)showGlossary
{
  NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
  [style setParagraphSpacing: METRICS_SPACE_12];
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  NSMutableArray<NSArray *> *headings = [NSMutableArray array];
  for (NSArray<NSString *> *entry in [VEGlossary entries])
    {
      AppendHeading(text, headings, entry[0],
                    [NSParagraphStyle defaultParagraphStyle]);
      Append(text, [entry[1] stringByAppendingString: @"\n"],
             METRICS_FONT_SYSTEM_REGULAR_13, style);
    }
  [self showText: text headings: headings title: _(@"Glossary")];
  [text release];
  [style release];
}

- (void)showKeyboardShortcuts
{
  NSMutableAttributedString *text = [[NSMutableAttributedString alloc] init];
  NSMutableArray<NSArray *> *headings = [NSMutableArray array];
  NSArray *groups = @[
    @[ _(@"In the timeline, after a click into it"),
       [VEHelpPanel timelineShortcuts] ],
    @[ _(@"Everywhere"),
       [VEHelpPanel shortcutsInMenu: [NSApp mainMenu]] ]
  ];
  /* The keys have longer names in some languages. */
  CGFloat column = 0.0;
  NSDictionary *font = @{ NSFontAttributeName: METRICS_FONT_SYSTEM_REGULAR_13 };
  for (NSArray *group in groups)
    for (NSArray<NSString *> *shortcut in group[1])
      column = MAX(column, [shortcut[0] sizeWithAttributes: font].width);
  column = ceil(column) + METRICS_SPACE_16;
  NSMutableParagraphStyle *row = [[NSMutableParagraphStyle alloc] init];
  NSTextTab *tab = [[NSTextTab alloc] initWithType: NSLeftTabStopType
                                          location: column];
  [row setTabStops: @[ tab ]];
  [row setHeadIndent: column];
  [tab release];
  for (NSArray *group in groups)
    {
      AppendHeading(text, headings, group[0], row);
      for (NSArray<NSString *> *shortcut in group[1])
        Append(text, [NSString stringWithFormat: @"%@\t%@\n", shortcut[0],
                                                 shortcut[1]],
               METRICS_FONT_SYSTEM_REGULAR_13, row);
      Append(text, @"\n", METRICS_FONT_SYSTEM_REGULAR_13, row);
    }
  [self showText: text headings: headings title: _(@"Keyboard Shortcuts")];
  [text release];
  [row release];
}

- (void)dealloc
{
  [_window release];
  [_textView release];
  [_contentsView release];
  [_headings release];
  [super dealloc];
}

@end
