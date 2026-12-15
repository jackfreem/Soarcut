#import <XCTest/XCTest.h>
#import "FlycutOperator.h"

// Shared isolated defaults and temporary save locations for operator and controller tests.
@interface FlycutTestCase : XCTestCase
@property (nonatomic, copy) NSString *tempDirectory;
- (FlycutOperator *)makeOperator;
- (bool)add:(NSString *)contents to:(FlycutOperator *)op;
- (FlycutOperator *)operatorWithClippings:(NSArray<NSString *> *)contents;
- (NSArray<NSString *> *)contentsOf:(FlycutOperator *)op;
- (NSArray<NSString *> *)filesUnderTempDirectory;
@end
