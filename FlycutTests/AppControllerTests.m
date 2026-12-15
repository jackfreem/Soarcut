#import "FlycutTestCase.h"
#import "AppController.h"

@interface AppController (MenuTesting)
- (void)updateMenuContaining:(NSString *)search;
- (void)activateSearchBox;
@end

@interface TrackingMenu : NSMenu
@property (nonatomic) NSUInteger cancellations;
@end

@implementation TrackingMenu
- (void)cancelTracking { self.cancellations++; }
@end

// Run the real key and menu handlers without a nib, global shortcuts, system
// pasteboard, synthesized keystrokes or a live status item.
@interface TestController : AppController
@property (nonatomic, copy) NSString *copied;
@property (nonatomic, copy) NSString *typed;
@property (nonatomic) NSUInteger pastes;
@property (nonatomic) NSUInteger choices;
@property (nonatomic) NSUInteger focusRequests;
@end

@implementation TestController
- (void)activateSearchBox { self.focusRequests++; }
- (void)showBezel {}
- (void)addClipToPasteboard:(NSString *)content { self.copied = content; }
- (void)noteClippingChosenWithSoarcutPasting:(BOOL)paste { self.choices++; }
- (void)fakeCommandV { self.pastes++; }
- (void)typeStringAsKeystrokes:(NSString *)content { self.typed = content; }
- (void)performSelector:(SEL)selector withObject:(id)object afterDelay:(NSTimeInterval)delay
{
	if (selector == @selector(fakeCommandV))
		[self fakeCommandV];
	else if (selector == @selector(typeStringAsKeystrokes:))
		[self typeStringAsKeystrokes:object];
	else
		[super performSelector:selector withObject:object afterDelay:delay];
}
@end

@interface AppControllerTests : FlycutTestCase
@property (nonatomic, strong) TestController *controller;
@property (nonatomic, strong) NSMenu *menu;
@property (nonatomic, strong) FlycutOperator *op;
@end

@implementation AppControllerTests
- (void)setUp
{
	[super setUp];
	[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"menuSelectionPastes"];
	self.op = [self operatorWithClippings:@[@"H"]];
	self.controller = [TestController new];
	self.menu = [[NSMenu alloc] initWithTitle:@"History"];
	[self.controller setValue:self.menu forKey:@"jcMenu"];
	[self.controller setValue:self.op forKey:@"flycutOperator"];
}

- (void)key:(NSString *)key
{
	NSUInteger flags = [key isEqualToString:@"S"] ? NSEventModifierFlagShift : 0;
	[self.controller processBezelKeyDown:[NSEvent keyEventWithType:NSEventTypeKeyDown
		location:NSZeroPoint modifierFlags:flags timestamp:0 windowNumber:0 context:nil
		characters:key charactersIgnoringModifiers:key isARepeat:NO keyCode:42]];
}

- (void)favorite:(NSString *)text
{
	[self add:text to:self.op];
	XCTAssertTrue([self.op saveFromStackToFavorites]);
}

- (void)render:(NSString *)search
{
	[self.controller updateMenuContaining:search];
	XCTestExpectation *ready = [self expectationWithDescription:@"Menu rendered on main queue"];
	dispatch_async(dispatch_get_main_queue(), ^{ [ready fulfill]; });
	[self waitForExpectations:@[ready] timeout:2];
}

- (void)testStatusMenuKeepsNativeTrackingAndFocusesSearchOnce
{
	TrackingMenu *menu = [[TrackingMenu alloc] initWithTitle:@"History"];
	[self.controller setValue:menu forKey:@"jcMenu"];
	// Multiple open callbacks must never cancel the menu or queue another popup.
	for (int i = 0; i < 10; i++)
		[self.controller menuWillOpen:menu];
	XCTAssertEqual(menu.cancellations, 0u);
	[self waitForMenuFocus];
	XCTAssertEqual(self.controller.focusRequests, 1u);
	[self.controller menuDidClose:menu];
}

- (void)testDismissingMenuBeforeSearchFocusCancelsPendingWork
{
	for (int i = 0; i < 10; i++) {
		[self.controller menuWillOpen:self.menu];
		[self.controller menuDidClose:self.menu];
	}
	[self waitForMenuFocus];
	XCTAssertEqual(self.controller.focusRequests, 0u);
}

- (void)waitForMenuFocus
{
	// Run past the delayed selector without showing a menu or moving real focus.
	XCTestExpectation *settled = [self expectationWithDescription:@"Menu focus callbacks settled"];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC),
		dispatch_get_main_queue(), ^{ [settled fulfill]; });
	[self waitForExpectations:@[settled] timeout:2];
}

- (void)testDeleteFavoriteThenEscapeKeepsHistoryMenuAndPasteAligned
{
	[NSUserDefaults.standardUserDefaults setInteger:2 forKey:@"savePreference"];
	[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"pasteMovesToTop"];
	[self favorite:@"F1"];
	[self favorite:@"F2"];
	[self favorite:@"F3"];
	[self key:@"f"];
	[self key:@"\x7f"];
	[self render:nil];
	[self key:@"\x1b"];
	XCTAssertFalse(self.op.favoritesStoreIsSelected);
	XCTAssertEqual(self.menu.numberOfItems, 2); // H and its Option alternate
	NSMenuItem *row = [self.menu itemAtIndex:0];
	XCTAssertEqualObjects(row.title, @"H");
	[self.controller processMenuClippingSelection:row];
	XCTAssertEqualObjects(self.controller.copied, row.title);
	XCTAssertEqual(self.controller.pastes, 1u);
	FlycutOperator *fresh = [self makeOperator];
	XCTAssertEqualObjects([self contentsOf:fresh], (@[@"H"]));
	[fresh switchToFavoritesStore];
	XCTAssertEqualObjects([self contentsOf:fresh], (@[@"F2", @"F1"]));
}

- (void)testSearchAndTypingFollowTheDisplayedClippingAcrossNewCopies
{
	[self add:@"unrelated" to:self.op];
	[self render:@"H"];
	[self add:@"H2" to:self.op];
	[self.controller processMenuClippingTypingSelection:[self.menu itemAtIndex:1]];
	XCTAssertEqualObjects(self.controller.typed, @"H");
	XCTAssertNil(self.controller.copied);
}

- (void)testRemovedRowCannotPasteOrTypeEvenWhenReplacedWithEqualText
{
	[self render:nil];
	for (NSNumber *move in @[@NO, @YES]) {
		[NSUserDefaults.standardUserDefaults setBool:move.boolValue forKey:@"pasteMovesToTop"];
		[self.op clearList];
		XCTAssertNil([self.op getPasteFromIndex:-1]);
		XCTAssertNil([self.op getPasteFromIndex:self.op.jcListCount]);
		[self.controller processMenuClippingSelection:[self.menu itemAtIndex:0]];
		[self.controller processMenuClippingTypingSelection:[self.menu itemAtIndex:1]];
		[self add:@"H" to:self.op];
		[self.controller processMenuClippingSelection:[self.menu itemAtIndex:0]];
		[self.controller processMenuClippingTypingSelection:[self.menu itemAtIndex:1]];
	}
	XCTAssertNil(self.controller.copied);
	XCTAssertNil(self.controller.typed);
	XCTAssertEqual(self.controller.pastes, 0u);
	XCTAssertEqual(self.controller.choices, 0u);
}

- (void)testCopyDuringFavoritesAndAfterEscapeSurvivesRelaunch
{
	[NSUserDefaults.standardUserDefaults setInteger:2 forKey:@"savePreference"];
	[self favorite:@"F1"];
	[self favorite:@"F2"];
	[self key:@"f"];
	[self.op setStackPositionToLastItem];
	XCTAssertFalse([self add:@"H" to:self.op]); // Compare against the top of History.
	XCTAssertTrue([self add:@"during" to:self.op]);
	XCTAssertEqualObjects(self.op.clippingAtStackPosition.contents, @"F1");
	[self key:@"\x1b"];
	XCTAssertEqualObjects(self.op.clippingAtStackPosition.contents, @"during");
	[self add:@"after" to:self.op];
	FlycutOperator *fresh = [self makeOperator];
	XCTAssertEqualObjects([self contentsOf:fresh], (@[@"after", @"during", @"H"]));
	[fresh switchToFavoritesStore];
	XCTAssertEqualObjects([self contentsOf:fresh], (@[@"F2", @"F1"]));
}

- (void)testHistoryMoveToTopKeepsFavoriteSelection
{
	[NSUserDefaults.standardUserDefaults setBool:YES forKey:@"pasteMovesToTop"];
	[self add:@"newer" to:self.op];
	[self favorite:@"F1"];
	[self favorite:@"F2"];
	[self key:@"f"];
	[self.op setStackPositionToLastItem];
	[self render:@"H"];
	[NSUserDefaults.standardUserDefaults setBool:NO forKey:@"menuSelectionPastes"];
	[self.controller processMenuClippingSelection:[self.menu itemAtIndex:0]];
	XCTAssertEqualObjects(self.controller.copied, @"H");
	XCTAssertEqual(self.controller.pastes, 0u);
	XCTAssertEqualObjects(self.op.clippingAtStackPosition.contents, @"F1");
	[self key:@"\x1b"];
	XCTAssertEqualObjects([self contentsOf:self.op], (@[@"H", @"newer"]));
}

- (void)testShiftSSavesAndDeletesOnlyTheFavorite
{
	[self favorite:@"F1"];
	[self key:@"f"];
	[self key:@"S"];
	XCTAssertFalse(self.op.favoritesStoreIsSelected);
	XCTAssertEqualObjects([self contentsOf:self.op], (@[@"H"]));
	[self.op switchToFavoritesStore];
	XCTAssertEqual(self.op.jcListCount, 0);
	NSString *file = self.filesUnderTempDirectory.firstObject;
	XCTAssertEqualObjects([NSString stringWithContentsOfFile:file encoding:NSNonLossyASCIIStringEncoding error:nil], @"F1");
}

- (void)testShiftSFailedWritePreservesBothLists
{
	NSURL *missing = [NSURL fileURLWithPath:[self.tempDirectory stringByAppendingPathComponent:@"missing"] isDirectory:YES];
	[NSUserDefaults.standardUserDefaults setURL:missing forKey:@"saveToLocation"];
	[self favorite:@"F1"];
	[self key:@"f"];
	[self key:@"S"];
	[self.controller metaKeysReleased];
	XCTAssertNil(self.controller.copied);
	XCTAssertEqual(self.controller.pastes, 0u);
	XCTAssertEqual(self.filesUnderTempDirectory.count, 0u);
	XCTAssertTrue(self.op.favoritesStoreIsSelected);
	XCTAssertEqualObjects([self contentsOf:self.op], (@[@"F1"]));
	[self key:@"\x1b"];
	XCTAssertEqualObjects([self contentsOf:self.op], (@[@"H"]));
}
@end
