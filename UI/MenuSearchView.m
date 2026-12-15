#import "MenuSearchView.h"

@implementation MenuSearchView {
    __weak NSSearchField *_field;
    BOOL _requestedFocus;
}

+ (instancetype)installForSearchField:(NSSearchField *)field
{
    // Keep the compiled nib's field, layout, delegate and action connections.
    NSMenuItem *item = field.enclosingMenuItem;
    NSView *content = item.view;
    if (!content)
        return nil;

    MenuSearchView *host = [[self alloc] initWithFrame:content.frame];
    host->_field = field;
    host.autoresizingMask = content.autoresizingMask;
    item.view = nil;
    content.frame = host.bounds;
    content.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [host addSubview:content];
    item.view = host;
    return host;
}

- (void)setMenuOpen:(BOOL)open
{
    if (_menuOpen == open)
        return;
    _menuOpen = open;
    _requestedFocus = NO;
    [self focusSearchIfReady];
}

- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self focusSearchIfReady];
}

- (void)focusSearchIfReady
{
    // Either callback can arrive first. Never take focus back after the user
    // has navigated to a result, even if AppKit rebuilds the menu views.
    NSSearchField *field = _field;
    NSWindow *window = field.window;
    if (!_menuOpen || _requestedFocus || !window || window != self.window)
        return;

    _requestedFocus = YES;
    if (!field.currentEditor)
        [window makeFirstResponder:field];
}
@end
