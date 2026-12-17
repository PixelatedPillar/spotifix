#pragma once
#import <UIKit/UIKit.h>

BOOL SGPortIsEdition(NSString *layout);
UIImage *SGPortEditionBackground(NSString *layout, UIImage *cover, CGSize size);
void SGPortDrawEditionCaption(CGContextRef context, NSString *layout, CGRect bounds, BOOL preview);
