/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "VEGlossary.h"

#import "VEBuildOptions.h"
#if VE_SPEECH
#import "VESpeechPreferences.h"
#endif

@implementation VEGlossary

+ (NSArray<NSArray<NSString *> *> *)terms
{
  return @[
    @[ _(@"Audio Fade In"),
       _(@"The sound starts silent and becomes as loud as it is. Takes away "
         @"the hard beginning of music.") ],
    @[ _(@"Audio Fade Out"),
       _(@"The sound becomes silent towards the end of the clip, instead of "
         @"breaking off.") ],
    @[ _(@"Bitrate"),
       _(@"How many bits per second a file spends on the video or the audio. "
         @"More looks and sounds better and makes a larger file.") ],
    @[ _(@"Blend Mode"),
       _(@"How the colors of a picture are combined with the track below. "
         @"Multiply darkens, Screen brightens and drops black.") ],
    @[ _(@"Clip"),
       _(@"A piece of media in the timeline. Cutting or changing it never "
         @"touches the file it comes from.") ],
    @[ _(@"Codec"),
       _(@"The method a file is compressed with, such as H.264. The device "
         @"that plays the film has to know it.") ],
    @[ _(@"Color Grade"),
       _(@"Shifts the colors of the shadows, the midtones and the highlights "
         @"separately, to correct a shot or to give the film a mood.") ],
    @[ _(@"Compressor"),
       _(@"Makes loud passages quieter, so that a voice stays even and can "
         @"be made louder as a whole.") ],
    @[ _(@"Crop"),
       _(@"Cuts off the edges of the picture, for example to leave out "
         @"something at the side.") ],
    @[ _(@"Cross Dissolve"),
       _(@"One picture melts into the next. Softens a cut or shows that time "
         @"has passed.") ],
    @[ _(@"De-Esser"),
       _(@"Turns down sharp S and T sounds of a voice and leaves the "
         @"rest of it alone.") ],
    @[ _(@"Dip to Black"),
       _(@"The first clip goes to black and the next one comes out of it. "
         @"Usual between two scenes.") ],
    @[ _(@"Dip to White"),
       _(@"The first clip goes to white and the next one comes out of it, "
         @"like a flash or a memory.") ],
    @[ _(@"Ducking"),
       _(@"Music becomes quieter by itself while somebody speaks, so that "
         @"the words can be understood.") ],
    @[ _(@"Enhance Voice"),
       _(@"Cleans, levels and limits a spoken recording with one click. "
         @"Made of the steps that a sound engineer takes, each of which "
         @"can be switched off.") ],
    @[ _(@"Expander"),
       _(@"The opposite of a compressor: makes what is quiet already "
         @"even quieter, such as the pauses between words.") ],
    @[ _(@"Flip Horizontally"),
       _(@"Swaps left and right, like a mirror.") ],
    @[ _(@"Flip Vertically"), _(@"Swaps top and bottom.") ],
    @[ _(@"Fly In"),
       _(@"The next picture flies in from the side and lands on the present "
         @"one.") ],
    @[ _(@"Frame"),
       _(@"One of the single pictures a film is made of, usually 24 to 60 "
         @"for every second. The smallest step in time.") ],
    @[ _(@"Freeze Frame"),
       _(@"Holds one picture of a video still for a while, to point at "
         @"something or to end on it.") ],
    @[ _(@"GOP"),
       _(@"Group of pictures: the frames from one complete picture in a "
         @"file to the next. Short ones are easier to seek in, long ones make "
         @"smaller files.") ],
    @[ _(@"Gain"),
       _(@"Raises or lowers the level of the audio, in decibels, before "
         @"the volume. Use it for a recording that is too quiet.") ],
    @[ _(@"Gap"),
       _(@"An empty place on the storyline, shown in black. Delete closes "
         @"it.") ],
    @[ _(@"Grow In"),
       _(@"The next picture grows out of the middle until it fills the "
         @"frame.") ],
    @[ _(@"Hard Cut"),
       _(@"One clip follows the other without a transition. Right for most "
         @"cuts of a film.") ],
    @[ _(@"High-Pass Filter"),
       _(@"Lets high sounds pass and takes away the low ones: rumble, "
         @"footsteps and wind.") ],
    @[ _(@"In Point"),
       _(@"Where the part of a shot begins that goes into the film. Set it "
         @"in the viewer before adding the shot. In the timeline it is where a "
         @"range begins.") ],
    @[ _(@"Keep Pitch"),
       _(@"Voices and music keep their pitch when the speed changes, instead "
         @"of getting higher or lower.") ],
    @[ _(@"Keyframe"),
       _(@"A value at one moment, such as a volume or a position. Between two "
         @"keyframes the value changes smoothly from one to the other.") ],
    @[ _(@"Leveler"),
       _(@"Slowly turns the volume up and down so that a speaker stays "
         @"equally loud over minutes. A compressor does the same within "
         @"a word.") ],
    @[ _(@"Lift"),
       _(@"Takes a range out of all tracks and leaves the gap, so that "
         @"nothing after it moves.") ],
    @[ _(@"Limiter"),
       _(@"Holds back the highest peaks so that nothing gets louder "
         @"than a fixed level and distorts.") ],
    @[ _(@"LUT"),
       _(@"Lookup table: a file that says for every color which one takes "
         @"its place. Cameras and colorists use them to pass on a look.") ],
    @[ _(@"Lower Third"),
       _(@"A title at the bottom of the picture, usually with the name "
         @"of the person who speaks.") ],
    @[ _(@"Marker"),
       _(@"A note at one moment of the film, on the ruler of the timeline. "
         @"The playhead can jump from one to the next.") ],
    @[ _(@"Multicam"),
       _(@"Several cameras filmed the same scene. Synchronize them by their "
         @"sound, then cut from one angle to the other while watching.") ],
    @[ _(@"Noise Gate"),
       _(@"Turns the sound down while it is quieter than -35 dB, which "
         @"removes hiss and hum in pauses. It does not take noise out of "
         @"speech.") ],
    @[ _(@"Noise Reduction"),
       _(@"Takes hiss, hum and fans out of speech. Unlike a noise gate "
         @"it works while somebody speaks, too.") ],
    @[ _(@"Normalize Loudness"),
       _(@"Brings the clip to the average loudness of television, so that "
         @"clips from different sources are equally loud.") ],
    @[ _(@"Nudge"),
       _(@"Moves a clip above or below the storyline by a single frame.") ],
    @[ _(@"Opacity"),
       _(@"How much a picture covers what is below it. At one hundred percent "
         @"nothing shines through.") ],
    @[ _(@"Out Point"),
       _(@"Where the part of a shot ends that goes into the film. Set it in "
         @"the viewer before adding the shot. In the timeline it is where a "
         @"range ends.") ],
    @[ _(@"Overlay Track"),
       _(@"A track above the storyline. A picture on it covers what is below "
         @"it, or shows in front of it when it is made smaller.") ],
    @[ _(@"Playhead"),
       _(@"The red line in the timeline. The viewer shows the picture under "
         @"it, and many commands work where it stands.") ],
    @[ _(@"Proxy"),
       _(@"A smaller copy of a video that plays or scrubs badly on this computer: a large picture, a demanding codec such as HEVC, or keyframes far apart. VideoEdit measures that, makes the proxy in the background and shows it while you edit. The exported film always uses the original.") ],
    @[ _(@"Random Dissolve"),
       _(@"The next picture appears in small grains all over the present "
         @"one.") ],
    @[ _(@"Reverb"),
       _(@"The echo of a room. Makes a dry recording sound as if it was "
         @"made in a hall.") ],
    @[ _(@"Reverse"),
       _(@"Plays the clip backwards, picture and sound.") ],
    @[ _(@"Ripple Delete"),
       _(@"Deletes a clip and lets everything after it move up, so that no "
         @"gap is left. Ripple Delete Range does it with a range, on all "
         @"tracks.") ],
    @[ _(@"Safe Areas"),
       _(@"Lines in the viewer that show how much some televisions cut off "
         @"at the edges. Keep titles inside of them.") ],
    @[ _(@"Snapping"),
       _(@"Clips that are moved or trimmed stick to cuts, markers and the "
         @"playhead when they come close.") ],
    @[ _(@"Solo"),
       _(@"Plays only this track and silences the others, to listen to it "
         @"alone.") ],
    @[ _(@"Spatial Conform"),
       _(@"How a clip of another shape stands in the frame: whole, with "
         @"black bars, or filling it, with its edges cut off.") ],
    @[ _(@"Speed"),
       _(@"Plays the selected clips slower or faster. Slow motion shows what "
         @"was too quick to see, time-lapse shortens a long wait.") ],
    @[ _(@"Split"),
       _(@"Cuts a clip in two at the playhead. Nothing is lost; the parts "
         @"can then be moved, changed or deleted on their own.") ],
    @[ _(@"Squeeze"),
       _(@"The next picture unfolds from one side and grows as wide as the "
         @"frame.") ],
    @[ _(@"Stabilization"),
       _(@"Takes the shaking out of a shot that was filmed by hand.") ],
    @[ _(@"Storyline"),
       _(@"The main track of the film. Its clips follow one another without "
         @"gaps; what is on the other tracks goes along with them.") ],
    @[ _(@"Timecode"),
       _(@"A place in the film as hours, minutes, seconds and frames, such "
         @"as 00:01:30:12.") ],
    @[ _(@"Transform"),
       _(@"The size, position and rotation of a picture in the frame.") ],
    @[ _(@"Transition"),
       _(@"The way one clip gives over to the next, such as a dissolve or a "
         @"wipe.") ],
    @[ _(@"Trim"),
       _(@"Makes a clip shorter or longer at its beginning or end. What is "
         @"cut away can be pulled out again.") ],
    @[ _(@"Video Fade In"),
       _(@"The picture comes out of black, or out of the picture below it. "
         @"Often the first moment of a film.") ],
    @[ _(@"Video Fade Out"),
       _(@"The picture goes to black, or to the picture below it. Often the "
         @"last moment of a film.") ],
    @[ _(@"White Balance"),
       _(@"Makes white and gray neutral when the light of a shot was too "
         @"orange or too blue.") ],
    @[ _(@"Wipe Left"),
       _(@"An edge moves to the left across the frame and uncovers the next "
         @"picture.") ],
    @[ _(@"Wipe Right"),
       _(@"An edge moves to the right across the frame and uncovers the next "
         @"picture.") ]
  ];
}

+ (NSArray<NSArray<NSString *> *> *)entries
{
  NSArray *terms = [self terms];
#if VE_SPEECH
  terms = [terms arrayByAddingObjectsFromArray: [VESpeechPreferences terms]];
#endif
  return [terms sortedArrayUsingComparator:
    ^NSComparisonResult(NSArray *a, NSArray *b) {
      return [a[0] localizedCaseInsensitiveCompare: b[0]];
    }];
}

+ (NSString *)explanationOfTerm:(NSString *)term
{
  static NSDictionary<NSString *, NSString *> *known = nil;
  if (known == nil)
    {
      NSMutableDictionary<NSString *, NSString *> *all =
        [NSMutableDictionary dictionary];
      for (NSArray<NSString *> *entry in [self entries])
        all[entry[0]] = entry[1];
      known = [all copy];
    }
  return known[term];
}

@end
