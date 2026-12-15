//
//  FlycutClipping.m
//  Flycut
//
//  Flycut by Gennadiy Potapov and contributors. Based on Jumpcut by Steve Cook.
//  Copyright 2011 General Arcade. All rights reserved.
//
//  This code is open-source software subject to the MIT License; see the homepage
//  at <https://github.com/TermiT/Flycut> for details.
//


#import "FlycutClipping.h"

@implementation FlycutClipping

-(id) init
{
    [self initWithContents:@""
                  withType:@""
         withDisplayLength:40
      withAppLocalizedName:@""
          withAppBundleURL:nil
             withTimestamp:0];
    return self;
}

-(id) initWithContents:(NSString *)contents withType:(NSString *)type withDisplayLength:(int)displayLength withAppLocalizedName:(NSString *)localizedName withAppBundleURL:(NSString*)bundleURL withTimestamp:(NSInteger)timestamp
{
    [super init];
    clipContents = [[[NSString alloc] init] retain];
    clipDisplayString = [[[NSString alloc] init] retain];
    clipType = [[[NSString alloc] init] retain];

    [self setContents:contents setDisplayLength:displayLength];
    [self setType:type];
    [self setAppLocalizedName:localizedName];
    [self setAppBundleURL:bundleURL];
    [self setTimestamp:timestamp];
    [self setHasName:false];
    
    return self;
}

/* - (id)initWithCoder:(NSCoder *)coder
{
    NSString * newContents;
    int newDisplayLength;
    NSString *newType;
    BOOL newHasName;
    if ( self = [super init]) {
        newContents = [NSString stringWithString:[coder decodeObject]];
        [coder decodeValueOfObjCType:@encode(int) at:&newDisplayLength];
        newType = [NSString stringWithString:[coder decodeObject]];
        [coder decodeValueOfObjCType:@encode(BOOL) at:&newHasName];
        [self 	     setContents:newContents
                setDisplayLength:newDisplayLength];
        [self setType:newType];
        [self setHasName:newHasName];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder
{
    int codeDisplayLength = [self displayLength];
    BOOL codeHasName = [self hasName];
    [coder encodeObject:[self contents]];
    [coder encodeValueOfObjCType:@encode(int) at:&codeDisplayLength];
    [coder encodeObject:[self type]];
    [coder encodeValueOfObjCType:@encode(BOOL) at:&codeHasName];
} */

-(void) setContents:(NSString *)newContents setDisplayLength:(int)newDisplayLength
{
    id old = clipContents;
    [newContents retain];
    clipContents = newContents;
    [old release];
    if ( newDisplayLength  > 0 ) {
        clipDisplayLength = newDisplayLength;
    }
   [self resetDisplayString];
}

-(void) setContents:(NSString *)newContents
{
    id old = clipContents;
    [newContents retain];
    clipContents = newContents;
    [old release];
    [self resetDisplayString];
}

-(void) setType:(NSString *)newType
{
    id old = clipType;
    [newType retain];
    clipType = newType;
    [old release];
}

-(void) setDisplayLength:(int)newDisplayLength
{
    if ( newDisplayLength > 0 && clipDisplayLength != newDisplayLength ) {
        clipDisplayLength = newDisplayLength;
        [self resetDisplayString];
    }
}

-(void) setAppLocalizedName:(NSString *)new
{
    id old = appLocalizedName;
    [new retain];
    appLocalizedName = new;
    [old release];
}

-(void) setAppBundleURL:(NSString *)new
{
    id old = appBundleURL;
    [new retain];
    appBundleURL = new;
    [old release];
}

-(void) setTimestamp:(NSInteger)newTimestamp
{
    clipTimestamp = newTimestamp;
}

-(void) setHasName:(BOOL)newHasName
{
        clipHasName = newHasName;
}

// Line terminators as understood by -getLineStart:end:contentsEnd:forRange:
// (LF, CR, NEL, LS, PS; CRLF is covered by its CR).
static inline BOOL FlycutIsLineBreak(unichar c)
{
    return c == 0x000A || c == 0x000D || c == 0x0085 || c == 0x2028 || c == 0x2029;
}

-(void) resetDisplayString
{
    // The display string is the first line of the clipping with leading and trailing
    // whitespace/newlines trimmed, cut to clipDisplayLength characters plus an ellipsis.
    // Only the characters that can influence that result are examined, so the cost does not
    // grow with the size of the clipping (clippings can be megabytes of single-line text).
    static NSCharacterSet *whitespaceSet = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        whitespaceSet = [[NSCharacterSet whitespaceAndNewlineCharacterSet] retain];
    });

    NSString *newDisplayString = nil;
    NSUInteger length = [clipContents length]; // 0 when clipContents is nil
    NSUInteger start = 0;

    // Skip leading whitespace/newlines.
    while ( start < length && [whitespaceSet characterIsMember:[clipContents characterAtIndex:start]] )
        start++;

    if ( start < length ) {
        // Find the end of the trimmed string by skipping trailing whitespace/newlines.
        // Since clipContents[start] is not whitespace, this stops at or after start.
        NSUInteger trimmedEnd = length;
        while ( [whitespaceSet characterIsMember:[clipContents characterAtIndex:trimmedEnd - 1]] )
            trimmedEnd--;

        // Scan to the first line break, but look at no more than clipDisplayLength + 1
        // characters: one extra tells us whether the line needs truncating.
        NSUInteger displayLength = clipDisplayLength > 0 ? (NSUInteger)clipDisplayLength : 0;
        NSUInteger scanEnd = MIN(trimmedEnd, start + displayLength + 1);
        NSUInteger lineEnd = start;
        while ( lineEnd < scanEnd && !FlycutIsLineBreak([clipContents characterAtIndex:lineEnd]) )
            lineEnd++;

        if ( lineEnd - start > displayLength ) {
            // Too long for display: cut at displayLength (UTF-16 units) and mark it.
            NSString *truncated = [clipContents substringWithRange:NSMakeRange(start, displayLength)];
            newDisplayString = [[truncated stringByAppendingString:@"…"] retain];
        } else {
            newDisplayString = [[NSString alloc] initWithString:[clipContents substringWithRange:NSMakeRange(start, lineEnd - start)]];
        }
    } else {
        newDisplayString = [[NSString alloc] initWithString:@""];
    }

    // We're resetting the display string, so release the old one.
    [clipDisplayString release];
    clipDisplayString = newDisplayString; // owned (+1) via retain/alloc above
}

-(NSString *) description
{
    NSString *description = [[super description] stringByAppendingString:@": "];
    description = [description stringByAppendingString:[self displayString]];   
    return description;
}

-(FlycutClipping *) clipping
{
    return self;
}

-(NSString *) contents
{
//    NSString *returnClipContents;
//    returnClipContents = [NSString stringWithString:clipContents];
//    return returnClipContents;
    return clipContents;
}

-(NSString *) appLocalizedName
{
    return appLocalizedName;
}

-(NSString *) appBundleURL
{
    return appBundleURL;
}

-(NSInteger) timestamp
{
    return clipTimestamp;
}

-(int) displayLength
{
    return clipDisplayLength;
}

-(NSString *) type
{
    return clipType;
}

-(NSString *) displayString
{
    // QUESTION
    // Why doesn't the below work?
    // NSString *returnClipDisplayString;
    // returnClipDisplayString = [NSString stringWithString:clipDisplayString];
    // return returnClipDisplayString;
    return clipDisplayString;
}

-(BOOL) hasName
{
    return clipHasName;
}

- (NSUInteger)hash {
    // Keep consistent with -isEqual:, which compares only the contents.
    return [clipContents hash];
}

- (BOOL)isEqual:(id)other {
    if (other == self)
        return YES;
    if (!other || ![other isKindOfClass:[self class]])
        return NO;
    FlycutClipping * otherClip = (FlycutClipping *)other;
    return (/*[self.type isEqualToString:otherClip.type] &&*/ // Type is under-utilized a this time and will mismatch on cross-device (macOS <-> iOS) usage.  This should be revisited once we have support for more than just raw text clippings.
            [self.contents isEqualToString:otherClip.contents]);
}



-(void) dealloc
{
    [clipContents release];
    [clipType release];
    [appLocalizedName release];
    [appBundleURL release];
    clipDisplayLength = 0;
    [clipDisplayString release];
    clipHasName = 0;
    [super dealloc];
}
@end
