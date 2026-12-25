class_name AdBuildMode
extends Object

## Platform-specific rewarded-ad mode packed into every export.
## A live unit is requested only when that platform's mode is exactly "production".
## Debug versus release does not select the mode. An empty or unknown value stays on test.
##
## IOS_MODE and ANDROID_MODE are the committed export selections.
## "production" requests that platform's live rewarded unit.
## "test" requests Google's official rewarded test unit.
## "diagnostic" also requests that Google unit and is applied only by
## tools/prepare_ios_ad_diagnostic.py or tools/prepare_android_ad_diagnostic.py
## for an internal checkout. Do not commit that rewrite.
const IOS_MODE := "production"
const ANDROID_MODE := "production"
## Plain markers an exported package can be scanned for. Each must name the same mode as its constant.
const IOS_OUTPUT_MARKER := "REEFRUN_IOS_AD_MODE=production"
const ANDROID_OUTPUT_MARKER := "REEFRUN_ANDROID_AD_MODE=production"
