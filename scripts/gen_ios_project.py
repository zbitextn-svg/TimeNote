#!/usr/bin/env python3
"""生成 iPhone 版的 Xcode 工程 iOS/TimeNote.xcodeproj。

iPhone 版与 Mac 版共用 Sources/TimeNoteApp/ 里的数据、同步、录音转写与导出代码（SHARED_FILES），
界面代码在 iOS/TimeNote/ 下。增删共用文件或 iOS 文件后重新运行：

    python3 scripts/gen_ios_project.py
"""
import hashlib
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IOS_DIR = os.path.join(ROOT, "iOS")
APP_DIR = os.path.join(IOS_DIR, "TimeNote")

# Mac 与 iPhone 共用的源文件（不含只属于 Mac 界面的文件）
SHARED_FILES = [
    "AppInfo.swift",
    "AppPaths.swift",
    "AttachmentService.swift",
    "DemoData.swift",
    "ExportService.swift",
    "LiveTranscriber.swift",
    "Models.swift",
    "Platform.swift",
    "RecordingService.swift",
    "RecoveryService.swift",
    "ReportExport.swift",
    "SQLiteDatabase.swift",
    "Sync.swift",
    "Theme.swift",
    "TimeNoteStore+Recording.swift",
    "TimeNoteStore.swift",
]

BUNDLE_ID = "com.frey.TimeNote.ios"


def app_version():
    """版本号与 Mac 版一致，读取 Sources/TimeNoteApp/AppInfo.swift"""
    with open(os.path.join(ROOT, "Sources", "TimeNoteApp", "AppInfo.swift"), encoding="utf-8") as f:
        match = re.search(r'static let version = "([0-9.]+)"', f.read())
    return match.group(1) if match else "1.0.0"
DEPLOYMENT_TARGET = "26.0"


def uid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()


def quote(value):
    if re.fullmatch(r"[A-Za-z0-9_./]+", value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    ios_files = sorted(f for f in os.listdir(APP_DIR) if f.endswith(".swift"))
    target = uid("target")
    project = uid("project")
    main_group = uid("group", "main")
    shared_group = uid("group", "shared")
    app_group = uid("group", "app")
    products_group = uid("group", "products")
    product_ref = uid("product")
    sources_phase = uid("phase", "sources")
    resources_phase = uid("phase", "resources")
    frameworks_phase = uid("phase", "frameworks")
    assets_ref = uid("file", "assets")
    assets_build = uid("build", "assets")
    plist_ref = uid("file", "plist")
    project_configs = uid("configs", "project")
    target_configs = uid("configs", "target")

    file_refs = []  # (id, name, path, type)
    build_files = []  # (id, file_id, name)
    for name in SHARED_FILES:
        ref = uid("file", "shared", name)
        file_refs.append((ref, name, name, "sourcecode.swift"))
        build_files.append((uid("build", "shared", name), ref, name))
    for name in ios_files:
        ref = uid("file", "app", name)
        file_refs.append((ref, name, name, "sourcecode.swift"))
        build_files.append((uid("build", "app", name), ref, name))

    lines = []
    w = lines.append
    w("// !$*UTF8*$!")
    w("{")
    w("\tarchiveVersion = 1;")
    w("\tclasses = {")
    w("\t};")
    w("\tobjectVersion = 77;")
    w("\tobjects = {")
    w("")
    w("/* Begin PBXBuildFile section */")
    for build_id, ref, name in build_files:
        w(f"\t\t{build_id} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};")
    w(f"\t\t{assets_build} /* Assets.xcassets in Resources */ = {{isa = PBXBuildFile; fileRef = {assets_ref} /* Assets.xcassets */; }};")
    w("/* End PBXBuildFile section */")
    w("")
    w("/* Begin PBXFileReference section */")
    for ref, name, path, kind in file_refs:
        w(f"\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = {quote(path)}; sourceTree = \"<group>\"; }};")
    w(f"\t\t{assets_ref} /* Assets.xcassets */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = \"<group>\"; }};")
    w(f"\t\t{plist_ref} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};")
    w(f"\t\t{product_ref} /* TimeNote.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = TimeNote.app; sourceTree = BUILT_PRODUCTS_DIR; }};")
    w("/* End PBXFileReference section */")
    w("")
    w("/* Begin PBXFrameworksBuildPhase section */")
    w(f"\t\t{frameworks_phase} /* Frameworks */ = {{")
    w("\t\t\tisa = PBXFrameworksBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXFrameworksBuildPhase section */")
    w("")
    w("/* Begin PBXGroup section */")
    w(f"\t\t{main_group} = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{app_group} /* TimeNote */,")
    w(f"\t\t\t\t{shared_group} /* Shared */,")
    w(f"\t\t\t\t{products_group} /* Products */,")
    w("\t\t\t);")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{app_group} /* TimeNote */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for ref, name, _, _ in file_refs:
        if name in ios_files:
            w(f"\t\t\t\t{ref} /* {name} */,")
    w(f"\t\t\t\t{assets_ref} /* Assets.xcassets */,")
    w(f"\t\t\t\t{plist_ref} /* Info.plist */,")
    w("\t\t\t);")
    w("\t\t\tpath = TimeNote;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{shared_group} /* Shared */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    for ref, name, _, _ in file_refs:
        if name in SHARED_FILES:
            w(f"\t\t\t\t{ref} /* {name} */,")
    w("\t\t\t);")
    w("\t\t\tname = Shared;")
    w("\t\t\tpath = ../Sources/TimeNoteApp;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w(f"\t\t{products_group} /* Products */ = {{")
    w("\t\t\tisa = PBXGroup;")
    w("\t\t\tchildren = (")
    w(f"\t\t\t\t{product_ref} /* TimeNote.app */,")
    w("\t\t\t);")
    w("\t\t\tname = Products;")
    w("\t\t\tsourceTree = \"<group>\";")
    w("\t\t};")
    w("/* End PBXGroup section */")
    w("")
    w("/* Begin PBXNativeTarget section */")
    w(f"\t\t{target} /* TimeNote */ = {{")
    w("\t\t\tisa = PBXNativeTarget;")
    w(f"\t\t\tbuildConfigurationList = {target_configs} /* Build configuration list for PBXNativeTarget \"TimeNote\" */;")
    w("\t\t\tbuildPhases = (")
    w(f"\t\t\t\t{sources_phase} /* Sources */,")
    w(f"\t\t\t\t{frameworks_phase} /* Frameworks */,")
    w(f"\t\t\t\t{resources_phase} /* Resources */,")
    w("\t\t\t);")
    w("\t\t\tbuildRules = (")
    w("\t\t\t);")
    w("\t\t\tdependencies = (")
    w("\t\t\t);")
    w("\t\t\tname = TimeNote;")
    w("\t\t\tproductName = TimeNote;")
    w(f"\t\t\tproductReference = {product_ref} /* TimeNote.app */;")
    w("\t\t\tproductType = \"com.apple.product-type.application\";")
    w("\t\t};")
    w("/* End PBXNativeTarget section */")
    w("")
    w("/* Begin PBXProject section */")
    w(f"\t\t{project} /* Project object */ = {{")
    w("\t\t\tisa = PBXProject;")
    w("\t\t\tattributes = {")
    w("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    w("\t\t\t\tLastSwiftUpdateCheck = 2700;")
    w("\t\t\t\tLastUpgradeCheck = 2700;")
    w("\t\t\t};")
    w(f"\t\t\tbuildConfigurationList = {project_configs} /* Build configuration list for PBXProject \"TimeNote\" */;")
    w("\t\t\tdevelopmentRegion = \"zh-Hans\";")
    w("\t\t\thasScannedForEncodings = 0;")
    w("\t\t\tknownRegions = (")
    w("\t\t\t\t\"zh-Hans\",")
    w("\t\t\t\tBase,")
    w("\t\t\t);")
    w(f"\t\t\tmainGroup = {main_group};")
    w(f"\t\t\tproductRefGroup = {products_group} /* Products */;")
    w("\t\t\tprojectDirPath = \"\";")
    w("\t\t\tprojectRoot = \"\";")
    w("\t\t\ttargets = (")
    w(f"\t\t\t\t{target} /* TimeNote */,")
    w("\t\t\t);")
    w("\t\t};")
    w("/* End PBXProject section */")
    w("")
    w("/* Begin PBXResourcesBuildPhase section */")
    w(f"\t\t{resources_phase} /* Resources */ = {{")
    w("\t\t\tisa = PBXResourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    w(f"\t\t\t\t{assets_build} /* Assets.xcassets in Resources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXResourcesBuildPhase section */")
    w("")
    w("/* Begin PBXSourcesBuildPhase section */")
    w(f"\t\t{sources_phase} /* Sources */ = {{")
    w("\t\t\tisa = PBXSourcesBuildPhase;")
    w("\t\t\tbuildActionMask = 2147483647;")
    w("\t\t\tfiles = (")
    for build_id, _, name in build_files:
        w(f"\t\t\t\t{build_id} /* {name} in Sources */,")
    w("\t\t\t);")
    w("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    w("\t\t};")
    w("/* End PBXSourcesBuildPhase section */")
    w("")

    common_project = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ENABLE_MODULES": "YES",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "ENABLE_USER_SCRIPT_SANDBOXING": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "IPHONEOS_DEPLOYMENT_TARGET": DEPLOYMENT_TARGET,
        "MTL_FAST_MATH": "YES",
        "SDKROOT": "iphoneos",
        "SWIFT_VERSION": "6.0",
        "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES",
    }
    debug_project = dict(common_project, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": "YES",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "ONLY_ACTIVE_ARCH": "YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG $(inherited)",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
    })
    release_project = dict(common_project, **{
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_NS_ASSERTIONS": "NO",
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "VALIDATE_PRODUCT": "YES",
    })
    target_settings = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "DEVELOPMENT_TEAM": "",
        "ENABLE_PREVIEWS": "YES",
        "GENERATE_INFOPLIST_FILE": "YES",
        "INFOPLIST_FILE": "TimeNote/Info.plist",
        "INFOPLIST_KEY_CFBundleDisplayName": "TimeNote",
        "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.productivity",
        "INFOPLIST_KEY_NSMicrophoneUsageDescription": "TimeNote 需要使用麦克风来录制现场声音。",
        "INFOPLIST_KEY_NSSpeechRecognitionUsageDescription": "TimeNote 会在本机把录音转成文字，录音不会上传。",
        "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
        "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations": "UIInterfaceOrientationPortrait",
        "LD_RUNPATH_SEARCH_PATHS": "$(inherited) @executable_path/Frameworks",
        "MARKETING_VERSION": app_version(),
        "OTHER_LDFLAGS": "-lsqlite3",
        "PRODUCT_BUNDLE_IDENTIFIER": BUNDLE_ID,
        "PRODUCT_NAME": "$(TARGET_NAME)",
        "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator",
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "TARGETED_DEVICE_FAMILY": "1",
    }

    def config(config_id, name, settings):
        w(f"\t\t{config_id} /* {name} */ = {{")
        w("\t\t\tisa = XCBuildConfiguration;")
        w("\t\t\tbuildSettings = {")
        for key in sorted(settings):
            w(f"\t\t\t\t{key} = {quote(settings[key])};")
        w("\t\t\t};")
        w(f"\t\t\tname = {name};")
        w("\t\t};")

    w("/* Begin XCBuildConfiguration section */")
    config(uid("config", "project", "Debug"), "Debug", debug_project)
    config(uid("config", "project", "Release"), "Release", release_project)
    config(uid("config", "target", "Debug"), "Debug", target_settings)
    config(uid("config", "target", "Release"), "Release", target_settings)
    w("/* End XCBuildConfiguration section */")
    w("")
    w("/* Begin XCConfigurationList section */")
    for list_id, owner, kind in [(project_configs, "project", "PBXProject"), (target_configs, "target", "PBXNativeTarget")]:
        w(f"\t\t{list_id} /* Build configuration list for {kind} \"TimeNote\" */ = {{")
        w("\t\t\tisa = XCConfigurationList;")
        w("\t\t\tbuildConfigurations = (")
        w(f"\t\t\t\t{uid('config', owner, 'Debug')} /* Debug */,")
        w(f"\t\t\t\t{uid('config', owner, 'Release')} /* Release */,")
        w("\t\t\t);")
        w("\t\t\tdefaultConfigurationIsVisible = 0;")
        w("\t\t\tdefaultConfigurationName = Release;")
        w("\t\t};")
    w("/* End XCConfigurationList section */")
    w("\t};")
    w(f"\trootObject = {project} /* Project object */;")
    w("}")

    out_dir = os.path.join(IOS_DIR, "TimeNote.xcodeproj")
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "project.pbxproj"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print(f"已生成 {out_dir}（共用 {len(SHARED_FILES)} 个文件，iOS 界面 {len(ios_files)} 个文件）")


if __name__ == "__main__":
    main()
