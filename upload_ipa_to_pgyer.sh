#!/bin/bash
# RikkarsiOS 上传与企业分发，兼容 macOS 自带 Bash 3.2。
set +x
if [ -z "${BASH_VERSION:-}" ] || [ -o posix ]; then exec /bin/bash "$0" "$@"; fi
set -Eeuo pipefail
umask 077
stage=初始化
step() { stage=$1; printf '\n[%s]\n' "$stage"; }
fail() { printf '[中断] %s：%s\n' "$stage" "$*" >&2; exit 1; }
trap 'rc=$?; printf "[中断] %s，退出码 %s，脚本第 %s 行。请查看上方错误。\n" "$stage" "$rc" "$LINENO" >&2; exit "$rc"' ERR
usage() {
    cat <<'HELP'
sh upload_ipa_to_pgyer.sh                     归档、导出企业 IPA 并上传蒲公英（邀请安装）
sh upload_ipa_to_pgyer.sh --check             检查 Release 配置、版本记录、日期和 Git 状态
sh upload_ipa_to_pgyer.sh --archive           只归档、导出并校验企业 IPA
sh upload_ipa_to_pgyer.sh --dry-run           归档、导出并读取配置，不上传
sh upload_ipa_to_pgyer.sh /路径/应用.ipa       跳过打包，上传指定 IPA
sh upload_ipa_to_pgyer.sh --dry-run 文件.ipa  只检查指定 IPA 和本地配置

--publish 等同于无参数运行，使用当前工作区。产物保存在 ~/RikkarsiOS-Releases/ 下的独立目录。
默认读取脚本旁 upload_pgyer.md 的 API key 和 App key。
可用 PGYER_API_KEY、PGYER_APP_KEY 覆盖配置。
HELP
}
mode=--publish
ipa=''
case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    --check|--archive|--publish) mode=$1; shift ;;
    --dry-run) mode=$1; shift; ipa=${1:-} ;;
    -*) usage >&2; exit 2 ;;
    *) ipa=${1:-} ;;
esac
if [[ -n $ipa ]]; then
    shift
    if [[ $ipa != /* ]]; then ipa="$PWD/$ipa"; fi
fi
[[ $# == 0 ]] || { usage >&2; exit 2; }
key=${PGYER_API_KEY:-}
app_key=${PGYER_APP_KEY:-}
unset PGYER_API_KEY PGYER_APP_KEY
cd "$(dirname "$0")"
app=RikkarsiOS
build=(xcodebuild -workspace "$app.xcworkspace" -scheme "$app" -configuration Release -destination generic/platform=iOS)
if [[ -n ${ENTERPRISE_TEAM_ID:-} ]]; then build+=("DEVELOPMENT_TEAM=$ENTERPRISE_TEAM_ID"); fi
work=''
cleanup() {
    rm -f "$work"/{files,notes,info,profile,token,result,signature,session,object,appkey,settings.log}
    rmdir "$work" || printf '临时目录未能移除，请检查 %s\n' "$work" >&2
}
trap 'if [[ -n $work ]]; then cleanup; fi' EXIT
trap 'exit 130' INT TERM HUP
value() { plutil -extract "$2" raw -o - "$1"; }
setting() { awk -v k="$1" '$1==k && $2=="=" {print $3; exit}' <<< "$settings"; }

# 把配置当作文本读取，避免执行 Markdown 中的内容。
config_value() {
    awk -v field="$1" '
        { sub(/：/, ":"); split($0, parts, ":") }
        tolower(parts[1]) ~ ("^[[:space:]]*" field "[[:space:]]*key[[:space:]]*$") {
            sub(/^[^:]*:[[:space:]]*/, ""); sub(/[[:space:]]+$/, ""); print; exit
        }
    ' upload_pgyer.md
}

read_config() {
    if [[ -f upload_pgyer.md ]]; then
        [[ -n $key ]] || key=$(config_value api)
        [[ -n $app_key ]] || app_key=$(config_value app)
    fi
    if [[ -z $key ]]; then
        key=$(/usr/bin/security find-generic-password -s RikkarsiOS.PGYER_API_KEY -a "$(id -un)" -w 2>/dev/null) ||
            fail '请在 upload_pgyer.md 填写 API key 或设置 PGYER_API_KEY'
    fi
    [[ -n $key ]] || fail '蒲公英 API key 为空'
}

# 只读取主应用的 Info.plist，不混入扩展、Watch App 或 Framework 的信息。
inspect_ipa() {
    [[ -f $ipa && -r $ipa && $ipa == *.[iI][pP][aA] ]] || fail "无法读取 IPA 文件 $ipa"
    unzip -Z1 "$ipa" > "$work/files" || fail '无法读取 IPA 压缩包'
    if grep -Eiq '(^|/)upload_pgyer\.md$' "$work/files"; then
        fail 'IPA 内包含 upload_pgyer.md，可能泄露密钥。请移除该资源后重新导出'
    fi
    main_info=$(awk -F/ 'NF == 3 && $1 == "Payload" && $2 ~ /\.app$/ && $3 == "Info.plist"' "$work/files")
    [[ -n $main_info && $main_info != *$'\n'* ]] || fail '无法定位唯一的主应用 Info.plist'
    unzip -p "$ipa" "$main_info" > "$work/info" || fail '读取主应用 Info.plist 失败'
    version=$(value "$work/info" CFBundleShortVersionString) || fail '缺少 IPA 版本号'
    bundle=$(value "$work/info" CFBundleIdentifier) || fail '缺少 IPA Bundle ID'
    [[ -n $version && -n $bundle ]] || fail 'IPA 版本或 Bundle ID 为空'
    printf 'IPA %s\nBundle ID %s，版本 %s\n' "$ipa" "$bundle" "$version"
}

release_notes() {
    : > "$work/notes"
    if [[ -f VersionUpdate.md ]]; then
        awk -v version="$version" '
            { sub(/\r$/, "") }
            /^##([[:space:]]|$)/ { if (found) exit; found=($2 == version); next }
            found {print}
        ' VersionUpdate.md > "$work/notes"
    fi
}

# 直接打包当前工作区，版本从 Release 配置及实际产物读取。
preflight() {
    local settings
    settings=$("${build[@]}" -showBuildSettings 2>"$work/settings.log" | awk '/^Build settings for action / {active=($NF=="RikkarsiOS:"); next} active') || {
        cat "$work/settings.log" >&2
        fail 'Xcode 无法读取 Release 配置，请检查上方错误'
    }
    version=$(setting MARKETING_VERSION)
    team=$(setting DEVELOPMENT_TEAM)
    bundle=$(setting PRODUCT_BUNDLE_IDENTIFIER)
    [[ -n $version && -n $team && -n $bundle ]] || fail '请检查 Xcode 的 Release 版本、签名团队和 Bundle ID'
    echo "Release $version / Team $team / Bundle ID $bundle"
}

# 保留原有发布检查供 --check 单独使用，不要求为了本地归档修改日志或提交代码。
check_release() {
    local title today changes bad=0
    today=$(TZ=Asia/Shanghai date +%F)
    [[ -f VersionUpdate.md ]] || fail '缺少 VersionUpdate.md'
    title=$(awk '/^##([[:space:]]|$)/ {sub(/\r$/, ""); print $2, $3; exit}' VersionUpdate.md)
    if [[ $title != "$version $today" ]]; then
        echo "[失败] 最新更新记录应为 ## $version $today"
        bad=1
    fi
    changes=$(git status --porcelain=v1 --untracked-files=all --ignore-submodules=none) || fail '无法读取 Git 状态'
    if [[ -n $changes ]]; then
        printf '[失败] 有未提交改动\n%s\n' "$changes"
        bad=1
    fi
    git ls-files --error-unmatch VersionUpdate.md >/dev/null || fail '版本记录未纳入 Git'
    [[ $bad == 0 ]] || fail '发布检查未通过'
    echo '发布检查通过'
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
    base="$HOME/RikkarsiOS-Releases"
    mkdir -p "$base"
    out=$(mktemp -d "$base/$(date +%Y%m%d-%H%M%S)-$version-XXXXXXXX")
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
    step 'Xcode Archive'
    echo "正在归档当前工作区，构建日志 $out/archive.log"
    "${build[@]}" -allowProvisioningUpdates -archivePath "$archive" archive > "$out/archive.log" 2>&1 || build_error "$out/archive.log"
    echo '归档成功'
    step '导出企业 IPA'
    xcodebuild "${export_args[@]}" > "$out/export.log" 2>&1 || build_error "$out/export.log"
    step '校验 IPA 版本和企业签名'
    files=("$out/Export/"*.ipa)
    [[ ${#files[@]} == 1 && -f ${files[0]} ]] || fail '未找到唯一 IPA'
    ipa=${files[0]}
    local expected_version=$version expected_bundle=$bundle
    inspect_ipa
    [[ $version == "$expected_version" && $bundle == "$expected_bundle" ]] || fail 'IPA 版本或 Bundle ID 不符'
    unzip -p "$ipa" "${main_info%/*}/embedded.mobileprovision" | security cms -D > "$work/profile" || fail '无法读取企业描述文件'
    [[ $(value "$work/profile" ProvisionsAllDevices) == true &&
       $(value "$work/profile" TeamIdentifier.0) == "$team" &&
       $(value "$work/profile" Entitlements.get-task-allow) == false ]] || fail '非指定团队的企业分发包'
    echo '企业 IPA 校验通过'
}

# https://www.pgyer.com/doc/view/api_upload
# API Key 通过标准输入传给 curl，临时签名和 App Key 仅写入私有目录。
api=https://www.pgyer.com/apiv2/app
http=(curl -q --silent --show-error --fail --proto '=https' --connect-timeout 15)
request() {
    local action=$1 output=$2 message
    shift 2
    printf '%s' "$key" | "${http[@]}" --max-time 25 --data-urlencode '_api_key@-' "$@" \
        -o "$output" "$api/$action" || fail "蒲公英 $action 请求失败，请检查网络和上方 HTTP 错误"
    code=$(value "$output" code) || fail "蒲公英 $action 返回格式异常"
    [[ $code =~ ^[0-9]+$ ]] || fail "蒲公英 $action 返回错误码格式异常"
    if [[ $code == 0 || ( $action == buildInfo && ( $code == 1246 || $code == 1247 ) ) ]]; then
        return 0
    fi
    message=$(value "$output" message 2>/dev/null) || message=''
    message=${message//"$key"/***}
    if [[ -n $app_key ]]; then message=${message//"$app_key"/***}; fi
    fail "蒲公英 $action 错误码 ${code}，$message"
}

publish_ipa() {
    local token="$work/token" result="$work/result" code endpoint object status deadline shortcut file build_key
    # 上传接口根据 IPA 识别应用。App Key 仅用于上传前核对已有应用。
    if [[ -n $app_key ]]; then
        step '核对蒲公英应用'
        printf '%s' "$app_key" > "$work/appkey"
        request view "$result" --data-urlencode "appKey@$work/appkey"
        [[ $(value "$result" data.buildType) == 1 && $(value "$result" data.buildIdentifier) == "$bundle" ]] ||
            fail 'IPA 与 App key 指向的 iOS 应用不符，已取消上传'
    fi

    step '获取蒲公英上传凭证（邀请安装）'
    request getCOSToken "$token" -d 'buildType=ios&buildInstallType=3' \
        --data-urlencode "buildUpdateDescription@$work/notes"
    endpoint=$(value "$token" data.endpoint) || fail '未返回上传地址'
    object=$(value "$token" data.key) || fail '未返回文件标识'
    [[ $endpoint == https://* && -n $object ]] || fail '上传地址或文件标识无效'
    value "$token" data.params.signature | tr -d '\r\n' > "$work/signature" || fail '未返回上传签名'
    value "$token" data.params.x-cos-security-token | tr -d '\r\n' > "$work/session" || fail '未返回上传令牌'
    [[ -s $work/signature && -s $work/session ]] || fail '上传签名或令牌为空'
    printf '%s' "$object" > "$work/object"

    step '上传 IPA 到蒲公英'
    file=${ipa//\\/\\\\}
    file=${file//\"/\\\"}
    status=$("${http[@]}" --max-time 900 -o /dev/null -w '%{http_code}' \
        -F "key=<$work/object" -F "signature=<$work/signature" -F "x-cos-security-token=<$work/session" \
        -F "file=@\"$file\";type=application/octet-stream" "$endpoint") || fail "文件传输失败，HTTP $status"
    [[ $status == 204 ]] || fail "上传未确认，HTTP $status"

    step '文件已发送，等待蒲公英确认发布'
    deadline=$((SECONDS + 300))
    while (( SECONDS < deadline )); do
        request buildInfo "$result" -G --data-urlencode "buildKey@$work/object"
        if [[ $code == 1246 || $code == 1247 ]]; then sleep 4; continue; fi
        build_key=$(value "$result" data.buildKey 2>/dev/null) || build_key=''
        if [[ -z $build_key ]]; then
            [[ $(value "$result" data.buildStatus) == published ]] || fail '无法确认发布结果，请先核对后台'
            echo '蒲公英已确认发布，未返回版本详情，请在后台查看。'
            return 0
        fi
        [[ $(value "$result" data.buildVersion) == "$version" && $(value "$result" data.buildIdentifier) == "$bundle" ]] ||
            fail '发布返回版本或 Bundle ID 不符或缺失，请先核对后台，避免重复上传'
        echo "蒲公英已确认发布 ${version}。"
        shortcut=$(value "$result" data.buildShortcutUrl 2>/dev/null) || shortcut=''
        if [[ $shortcut =~ ^[A-Za-z0-9_-]+$ ]]; then echo "安装链接 https://www.pgyer.com/$shortcut"; fi
        return 0
    done
    fail '发布状态查询超时，请先核对后台再重试'
}

work=$(mktemp -d /tmp/RikkarsiOS-pgyer.XXXXXXXX)
if [[ -n $ipa ]]; then
    step '检查指定 IPA'
    inspect_ipa
    read_config
else
    step '读取 Xcode Release 配置'
    preflight
    if [[ $mode == --check ]]; then check_release; exit 0; fi
    if [[ $mode != --archive ]]; then read_config; fi
    archive_ipa
    [[ $mode != --archive ]] || exit 0
fi
if [[ $mode == --dry-run ]]; then
    echo '本地检查通过，未上传至蒲公英。'
    exit 0
fi
release_notes
publish_ipa
