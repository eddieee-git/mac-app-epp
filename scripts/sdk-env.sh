# 다른 스크립트가 `source`로 읽는다. Command Line Tools만으로 빌드되는 SDK를 고른다.
#
# macOS 27.2 SDK(Swift 6.4)부터 SwiftUI의 @State가 매크로가 되어 SwiftUIMacros 플러그인을 쓰는데, 이 플러그인은 Xcode에만 있고
# Command Line Tools에는 없다. 그래서 기본 SDK가 그 플러그인을 쓰고 플러그인이 없으면, 쓰지 않는 SDK 중 가장 새것을 고른다.
# SDKROOT를 직접 주면 그대로 쓴다.
if [[ -z "$SDKROOT" ]]; then
    _epp_needs_macros() {
        grep -qs 'module: "SwiftUIMacros", type: "StateMacro"' \
            "$1/System/Library/Frameworks/SwiftUICore.framework/Modules/SwiftUICore.swiftmodule/arm64e-apple-macos.swiftinterface"
    }
    _epp_default_sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null)
    _epp_plugins="$(dirname "$(xcrun --find swiftc)")/../lib/swift/host/plugins"
    if [[ -n "$_epp_default_sdk" ]] && _epp_needs_macros "$_epp_default_sdk" \
        && [[ ! -e "$_epp_plugins/libSwiftUIMacros.dylib" ]]; then
        for _epp_sdk in $(ls -d "$(dirname "$_epp_default_sdk")"/MacOSX[0-9]*.sdk 2>/dev/null | sort -rV); do
            if ! _epp_needs_macros "$_epp_sdk"; then
                export SDKROOT="$_epp_sdk"
                echo "SDK: $(basename "$_epp_sdk") (기본 SDK는 Command Line Tools에 없는 SwiftUIMacros가 필요해요)" >&2
                break
            fi
        done
        [[ -n "$SDKROOT" ]] || echo "SwiftUIMacros 없이 빌드되는 SDK를 찾지 못했어요" >&2
    fi
    unset -f _epp_needs_macros
    unset _epp_default_sdk _epp_plugins _epp_sdk
fi
