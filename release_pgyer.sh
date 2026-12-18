#!/bin/bash
# RikkarsiOS 企业分发，兼容 macOS 自带 Bash 3.2。
set +x
if [ -z "${BASH_VERSION:-}" ] || [ -o posix ]; then exec /bin/bash "$0" "$@"; fi
set -Eeuo pipefail
umask 077
stage=初始化
step() { stage=$1; printf '\n[%s]\n' "$stage"; }
fail() { printf '[中断] %s：%s\n' "$stage" "$*" >&2; exit 1; }
trap 'rc=$?; printf "[中断] %s，退出码 %s，脚本第 %s 行。请查看上方错误。\n" "$stage" "$rc" "$LINENO" >&2; exit "$rc"' ERR
usage() { printf '%s\n' 'sh release_pgyer.sh  自动预检、打包、发布（邀请安装）' '可选参数 --check 仅预检，--archive 仅打包，--publish 完整发布'; }
mode=${1---publish}
[[ $# -le 1 ]] || { usage; exit 2; }
case "$mode" in
    --check|--archive|--publish) ;;
    -h|--help) usage; exit 0 ;;
    *) usage; exit 2 ;;
esac
key=${PGYER_API_KEY:-}
unset PGYER_API_KEY
cd "$(dirname "$0")"
app=RikkarsiOS
build=(xcodebuild -workspace "$app.xcworkspace" -scheme "$app" -configuration Release -destination generic/platform=iOS)
if [[ -n ${ENTERPRISE_TEAM_ID:-} ]]; then build+=("DEVELOPMENT_TEAM=$ENTERPRISE_TEAM_ID"); fi
work=''
cleanup() {
    rm -f "$work"/{settings,notes,info,profile,token,result,signature,session,object}
    rmdir "$work" || printf '临时目录未能移除，请检查 %s\n' "$work" >&2
}
trap 'if [[ -n $work ]]; then cleanup; fi' EXIT
trap 'exit 130' INT TERM HUP
value() { plutil -extract "$2" raw -o - "$1"; }
setting() { awk -v k="$1" '$1==k && $2=="=" {print $3; exit}' <<< "$settings"; }

# 第一条二级标题为最新版本，遇到下一条即结束。
preflight() {
    local title pattern recorded day today changes bad=0
    branch=$(git symbolic-ref --short HEAD) || fail '请先切换到本地分支'
    revision=$(git rev-parse HEAD)
    [[ -f VersionUpdate.md ]] || fail '缺少 VersionUpdate.md'
    title=$(awk '/^##([[:space:]]|$)/ {sub(/\r$/, ""); print; exit}' VersionUpdate.md)
    pattern='^##[[:space:]]+([0-9]+(\.[0-9]+){0,2})[[:space:]]+([0-9]{4}-[0-9]{2}-[0-9]{2})[[:space:]]*$'
    [[ $title =~ $pattern ]] || fail '首个二级标题应形如 ## 1.0.0  2026-12-18'
    recorded=${BASH_REMATCH[1]}; day=${BASH_REMATCH[3]}
    local settings
    settings=$("${build[@]}" -showBuildSettings | awk '/^Build settings for action / {active=($NF=="RikkarsiOS:"); next} active') || fail 'Xcode 无法读取 Release 配置，请检查上方错误'
    version=$(setting MARKETING_VERSION); team=$(setting DEVELOPMENT_TEAM); bundle=$(setting PRODUCT_BUNDLE_IDENTIFIER)
    [[ -n $version ]] || fail '无法读取主应用 Release 版本'
    today=$(TZ=Asia/Shanghai date +%F)
    changes=$(git status --porcelain=v1 --untracked-files=all --ignore-submodules=none)
    if [[ $recorded == "$version" ]]; then echo "[通过] 版本 $version"; else echo "[失败] 记录 $recorded / Release $version"; bad=1; fi
    if [[ $day == "$today" ]]; then echo "[通过] 北京日期 $today"; else echo "[失败] 记录 $day / 北京日期 $today"; bad=1; fi
    if [[ -n $changes ]]; then printf '[失败] %s 有未提交改动：\n%s\n' "$branch" "$changes"; bad=1; else echo "[通过] $branch @ ${revision:0:10}"; fi
    [[ $bad == 0 ]] || fail '发布预检未通过'
    git ls-files --error-unmatch VersionUpdate.md >/dev/null || fail '版本记录未纳入 Git'
    release_date=$today
    state="$branch|$revision|$version|$today|$team|$bundle"
}

build_error() {
    local log=$1
    awk -v team="$team" -v bundle="$bundle" '
        /No Accounts/ && !account++ {print "[No Accounts] 当前 xcodebuild 未加载团队 " team " 的可用账号，无法确认远程签名权限。若 Organizer 能导出，请在登录用户的终端中对照执行。"}
        /No profiles for/ && !profile++ {print "[No profiles] 请核对 " bundle " 的 In-House 描述文件"}
        /No signing certificate/ && !cert++ {print "[签名失败] 请核对分发证书及其私钥"}
    ' "$log" >&2
    fail "Xcode 执行失败，日志 $log"
}

archive_ipa() {
    local base out options archive files
    local today=$1
    [[ -n $team && -n $bundle ]] || fail '请检查企业团队和 Bundle ID，可指定 ENTERPRISE_TEAM_ID'
    base="$HOME/RikkarsiOS-Releases"
    mkdir -p "$base"
    out=$(mktemp -d "$base/$today-$version-${revision:0:8}-XXXXXXXX")
    options="$out/ExportOptions.plist"; archive="$out/$app.xcarchive"
    echo "输出目录 $out"
    plutil -create xml1 "$options"
    plutil -insert method -string enterprise "$options"
    plutil -insert teamID -string "$team" "$options"
    # 与 Organizer 成功导出的企业包保持一致，允许 Xcode 使用远程签名。
    plutil -insert destination -string export "$options"
    plutil -insert stripSwiftSymbols -bool YES "$options"
    plutil -insert thinning -string '<none>' "$options"
    local export_args=(-exportArchive -archivePath "$archive" -exportPath "$out/Export" -exportOptionsPlist "$options")
    step '企业签名配置'
    echo "Team $team / Bundle ID $bundle"
    if [[ -n ${ENTERPRISE_PROFILE_UUID:-} ]]; then
        [[ $ENTERPRISE_PROFILE_UUID =~ ^[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$ ]] || fail 'ENTERPRISE_PROFILE_UUID 格式无效'
        [[ $bundle =~ ^[A-Za-z0-9.-]+$ ]] || fail 'Bundle ID 格式无效'
        plutil -insert signingStyle -string manual "$options"
        /usr/libexec/PlistBuddy -c 'Add :provisioningProfiles dict' -c "Add :provisioningProfiles:$bundle string $ENTERPRISE_PROFILE_UUID" "$options"
        echo '按指定的本机企业描述文件导出'
    else
        plutil -insert signingStyle -string automatic "$options"
        export_args+=(-allowProvisioningUpdates)
        echo '由 Xcode 自动选择企业描述文件'
    fi
    if ! security find-identity -v -p codesigning | awk '/Distribution:/ {found=1} END {exit !found}'; then
        echo '[提示] 当前未检测到本地有效分发签名身份，继续由 Xcode 检查签名。'
    fi
    step 'Xcode Archive'
    "${build[@]}" -allowProvisioningUpdates -archivePath "$archive" archive > "$out/archive.log" 2>&1 || build_error "$out/archive.log"
    echo '归档成功'
    step '导出企业 IPA'
    xcodebuild "${export_args[@]}" > "$out/export.log" 2>&1 || build_error "$out/export.log"
    step '校验 IPA 版本和企业签名'
    work=$(mktemp -d "$out/private.XXXXXXXX")
    files=("$out/Export/"*.ipa)
    [[ ${#files[@]} == 1 && -f ${files[0]} ]] || fail '未找到唯一 IPA'
    ipa=${files[0]}
    unzip -p "$ipa" 'Payload/*.app/Info.plist' > "$work/info"
    [[ $(value "$work/info" CFBundleShortVersionString) == "$version" && $(value "$work/info" CFBundleIdentifier) == "$bundle" ]] || fail 'IPA 版本或 Bundle ID 不符'
    unzip -p "$ipa" 'Payload/*.app/embedded.mobileprovision' | security cms -D > "$work/profile"
    [[ $(value "$work/profile" ProvisionsAllDevices) == true && $(value "$work/profile" TeamIdentifier.0) == "$team" ]] || fail '非指定团队的企业分发包'
    echo "企业 IPA $ipa"
}

# API Key 通过标准输入传给 curl，不写入脚本或命令行参数。
publish_ipa() {
    local api token result code endpoint object status deadline shortcut
    api=https://www.pgyer.com/apiv2/app
    token="$work/token"; result="$work/result"
    local http=(curl -q --silent --show-error --fail --proto '=https' --connect-timeout 15)
    printf '%s' "$key" | "${http[@]}" --max-time 30 --data-urlencode '_api_key@-' -d 'buildType=ios&buildInstallType=3' \
        --data-urlencode "buildUpdateDescription@$work/notes" -o "$token" "$api/getCOSToken"
    code=$(value "$token" code)
    [[ $code == 0 ]] || fail "蒲公英预上传错误码 $code"
    endpoint=$(value "$token" data.endpoint); object=$(value "$token" data.key)
    [[ $endpoint == https://* && -n $object ]] || fail '上传地址或文件标识无效'
    value "$token" data.params.signature | tr -d '\r\n' > "$work/signature"
    value "$token" data.params.x-cos-security-token | tr -d '\r\n' > "$work/session"
    printf '%s' "$object" > "$work/object"
    step '上传企业 IPA 到蒲公英'
    status=$("${http[@]}" --max-time 900 -o /dev/null -w '%{http_code}' \
        -F "key=<$work/object" -F "signature=<$work/signature" -F "x-cos-security-token=<$work/session" \
        -F "file=@\"$ipa\";type=application/octet-stream" "$endpoint")
    [[ $status == 204 ]] || fail "上传未确认，HTTP $status"
    step '文件已发送，等待蒲公英确认发布'
    deadline=$((SECONDS + 300))
    while (( SECONDS < deadline )); do
        printf '%s' "$key" | "${http[@]}" --max-time 25 -G --data-urlencode '_api_key@-' \
            --data-urlencode "buildKey@$work/object" -o "$result" "$api/buildInfo"
        code=$(value "$result" code)
        case "$code" in
            1246|1247) sleep 4 ;;
            0)
                if ! value "$result" data.buildKey >/dev/null 2>&1; then
                    [[ $(value "$result" data.buildStatus) == published ]] || fail '无法确认发布结果'
                fi
                [[ $(value "$result" data.buildVersion) == "$version" && $(value "$result" data.buildIdentifier) == "$bundle" ]] || fail '发布返回版本或 Bundle ID 不符或缺失，请先核对后台，避免重复上传'
                echo '蒲公英已确认发布。'
                shortcut=$(value "$result" data.buildShortcutUrl 2>/dev/null || true)
                if [[ $shortcut =~ ^[A-Za-z0-9_-]+$ ]]; then echo "https://www.pgyer.com/$shortcut"; fi
                return 0 ;;
            *) fail "蒲公英发布错误码 $code，请核对后台" ;;
        esac
    done
    fail '发布状态查询超时，请先核对后台再重试'
}

step '发布预检'
preflight
[[ $mode != --check ]] || exit 0
initial=$state
step '准备打包和发布配置'
if [[ $mode == --publish && -z $key ]]; then
    key=$(/usr/bin/security find-generic-password -s RikkarsiOS.PGYER_API_KEY -a "$(id -un)" -w 2>/dev/null) || fail '无法读取蒲公英密钥，请检查本机钥匙串或 PGYER_API_KEY'
    [[ -n $key ]] || fail '蒲公英钥匙串条目为空'
fi
archive_ipa "$release_date"
if [[ $mode == --publish ]]; then
    git show "$revision:VersionUpdate.md" | awk '/^##([[:space:]]|$)/ {n++; next} n==1 {sub(/\r$/, ""); print}' > "$work/notes"
    step '上传前复检'
    preflight
    [[ $initial == "$state" ]] || fail '打包期间分支、提交或配置发生变化'
    step '获取蒲公英上传凭证'
    publish_ipa
fi
