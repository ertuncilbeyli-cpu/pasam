// PasamKafa.swift'teki 3B kafayı (Mac'teki robotun aynısı) React Native'e görünüm olarak tanıtır.
#import <React/RCTViewManager.h>
#import "Pasam-Swift.h"

@interface PasamKafaManager : RCTViewManager
@end

@implementation PasamKafaManager
RCT_EXPORT_MODULE()
- (UIView *)view { return [PasamKafaView new]; }
RCT_EXPORT_VIEW_PROPERTY(durum, NSString)
RCT_EXPORT_VIEW_PROPERTY(caliyor, BOOL)
RCT_EXPORT_VIEW_PROPERTY(dokunma, double)
RCT_EXPORT_METHOD(seviye:(double)s) { [PasamKafaView seviyeAyarla:s]; }
@end
