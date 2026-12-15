#import <Cocoa/Cocoa.h>

// Hosts the existing nib content for the Search menu item.
@interface MenuSearchView : NSView
+ (instancetype)installForSearchField:(NSSearchField *)field;
@property (nonatomic, getter=isMenuOpen) BOOL menuOpen;
@end
