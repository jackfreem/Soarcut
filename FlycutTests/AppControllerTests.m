#import "FlycutTestCase.h"
#import "AppController.h"
#import "MenuSearchView.h"

@interface AppController (MenuTesting)
- (void)updateMenuContaining:(NSString *)search;
- (void)openMenu:(NSMenu *)menu modifierFlags:(NSEventModifierFlags)flags;
@end

@interface TrackingMenu : NSMenu
@property (nonatomic) NSUInteger cancellations;
@end

@implementation TrackingMenu
- (void)cancelTracking { self.cancellations++; }
@end

// Exercise real AppKit responder changes without ordering a window onscreen.
@interface SearchTestWindow : NSWindow
@property (nonatomic) NSUInteger searchRequests;
@property (nonatomic) BOOL rejectSearch;
@end

@implementation SearchTestWindow
- (BOOL)makeFirstResponder:(NSResponder *)responder
{
	if ([responder isKindOfClass:NSSearchField.class]) {
		self.searchRequests++;
		if (self.rejectSearch)
			return NO;
	}
	return [super makeFirstResponder:responder];
}
@end

// Run the real key and menu handlers without a nib, global shortcuts, system
// pasteboard, synthesized keystrokes or a live status item.
@interface TestController : AppController
@property (nonatomic, copy) NSString *copied;
@property (nonatomic, copy) NSString *typed;
@property (nonatomic) NSUInteger pastes;
@property (nonatomic) NSUInteger choices;
@property (nonatomic) BOOL capturePaused;
@end

@implementation TestController
- (bool)toggleMenuIconDisabled { self.capturePaused = !self.capturePaused; return self.capturePaused; }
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

- (SearchTestWindow *)prepareSearchMenu
{
	[NSApplication sharedApplication];
	self.menu = [[TrackingMenu alloc] initWithTitle:@"History"];
	NSView *row = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 34)];
	NSSearchField *field = [[NSSearchField alloc] initWithFrame:NSMakeRect(10, 5, 220, 24)];
	[row addSubview:field];
	[self.menu addItemWithTitle:@"Search" action:nil keyEquivalent:@""].view = row;
	MenuSearchView *host = [MenuSearchView installForSearchField:field];
	XCTAssertNotNil(host);
	[self.controller setValue:self.menu forKey:@"jcMenu"];
	[self.controller setValue:field forKey:@"searchBox"];
	[self.controller setValue:host forKey:@"menuSearchView"];
	[self.controller setValue:@(self.menu.numberOfItems) forKey:@"jcMenuBaseItemsCount"];
	return [[SearchTestWindow alloc] initWithContentRect:row.bounds styleMask:NSWindowStyleMaskBorderless
		backing:NSBackingStoreBuffered defer:NO];
}

- (void)testSearchFocusFollowsAttachmentOncePerOpening
{
	SearchTestWindow *window = [self prepareSearchMenu];
	NSSearchField *field = [self.controller valueForKey:@"searchBox"];
	NSView *host = [self.menu itemAtIndex:0].view;
	[self.controller menuWillOpen:self.menu];
	XCTAssertEqual(window.searchRequests, 0u);
	[window.contentView addSubview:host];
	XCTAssertEqual(window.searchRequests, 1u);
	XCTAssertNotNil(field.currentEditor);
	XCTAssertEqual(window.firstResponder, field.currentEditor);

	// Repeated callbacks and menu layout changes must not steal focus back.
	[window makeFirstResponder:nil];
	[self.controller menuWillOpen:self.menu];
	[host removeFromSuperview];
	[window.contentView addSubview:host];
	XCTAssertEqual(window.searchRequests, 1u);
	XCTAssertNil(field.currentEditor);
	XCTAssertEqual(((TrackingMenu *)self.menu).cancellations, 0u);

	[self.controller menuDidClose:self.menu];
	[host removeFromSuperview];
	[self.controller menuWillOpen:self.menu];
	[window.contentView addSubview:host];
	XCTAssertEqual(window.searchRequests, 2u);
	XCTAssertNotNil(field.currentEditor);
}

- (void)testDismissalBeforeAttachmentLeavesSearchAlone
{
	SearchTestWindow *window = [self prepareSearchMenu];
	for (int i = 0; i < 10; i++) {
		[self.controller menuWillOpen:self.menu];
		[self.controller menuDidClose:self.menu];
	}
	[window.contentView addSubview:[self.menu itemAtIndex:0].view];
	XCTAssertEqual(window.searchRequests, 0u);

	// Also handle attachment before the open callback.
	[self.controller menuWillOpen:self.menu];
	XCTAssertEqual(window.searchRequests, 1u);
}

- (void)testRefusedFocusWaitsForNextMenuOpening
{
	SearchTestWindow *window = [self prepareSearchMenu];
	window.rejectSearch = YES;
	NSView *host = [self.menu itemAtIndex:0].view;
	[self.controller menuWillOpen:self.menu];
	[window.contentView addSubview:host];
	[host removeFromSuperview];
	[window.contentView addSubview:host];
	XCTAssertEqual(window.searchRequests, 1u);
	XCTAssertEqual(((TrackingMenu *)self.menu).cancellations, 0u);

	[self.controller menuDidClose:self.menu];
	window.rejectSearch = NO;
	[self.controller menuWillOpen:self.menu];
	XCTAssertEqual(window.searchRequests, 2u);
}

- (void)testSearchAlreadyEditingKeepsItsSelection
{
	SearchTestWindow *window = [self prepareSearchMenu];
	[window.contentView addSubview:[self.menu itemAtIndex:0].view];
	NSSearchField *field = [self.controller valueForKey:@"searchBox"];
	field.stringValue = @"sample";
	[window makeFirstResponder:field];
	XCTAssertNotNil(field.currentEditor);
	field.currentEditor.selectedRange = NSMakeRange(2, 1);
	[self.controller menuWillOpen:self.menu];
	XCTAssertEqual(window.searchRequests, 1u);
	XCTAssertTrue(NSEqualRanges(field.currentEditor.selectedRange, NSMakeRange(2, 1)));
}

- (void)testFilteringKeepsSearchFocusedWhileResultsChange
{
	SearchTestWindow *window = [self prepareSearchMenu];
	NSSearchField *field = [self.controller valueForKey:@"searchBox"];
	[self add:@"Zebra" to:self.op];
	[self add:@"Cat" to:self.op];
	[self add:@"Zinc" to:self.op];
	[self render:nil];
	[self.controller menuWillOpen:self.menu];
	NSMenuItem *searchItem = field.enclosingMenuItem;
	[window.contentView addSubview:searchItem.view];
	NSText *editor = field.currentEditor;
	XCTAssertNotNil(editor);
	field.stringValue = @"z";
	[self render:field.stringValue];
	XCTAssertEqualObjects([self.menu itemAtIndex:0].title, @"Zinc");
	XCTAssertEqualObjects([self.menu itemAtIndex:2].title, @"Zebra");
	XCTAssertEqual([self.menu itemAtIndex:4], searchItem);
	XCTAssertEqual(window.firstResponder, editor);
	XCTAssertEqual(window.searchRequests, 1u);
}

- (void)testOptionClickTogglesCaptureWithoutFocusingSearch
{
	SearchTestWindow *window = [self prepareSearchMenu];
	[self.controller openMenu:self.menu modifierFlags:NSEventModifierFlagOption];
	XCTAssertTrue(self.op.storeDisabled);
	[window.contentView addSubview:[self.menu itemAtIndex:0].view];
	[self.controller openMenu:self.menu modifierFlags:NSEventModifierFlagOption];
	XCTAssertFalse(self.op.storeDisabled);
	XCTAssertEqual(((TrackingMenu *)self.menu).cancellations, 2u);
	XCTAssertEqual(window.searchRequests, 0u);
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
