"""koe: azooKey.xcodeproj に Dynamic Island 表示用のウィジェット拡張（KoeWidget）を足す。
Mac の Xcode が無いので、プロジェクトファイルを直接書き換える。何度実行しても同じ結果になる（追加済みなら何もしない）。

  python scripts/koe_add_widget.py
"""
import re
import sys

P = "azooKey.xcodeproj/project.pbxproj"
s = open(P, encoding="utf-8").read()
if "KoeWidget.appex" in s:
    print("already patched")
    sys.exit(0)

ID = {k: f"C0E000000000000000000{n:03d}" for n, k in enumerate([
    "appex_ref", "appex_embed", "grp_widget", "grp_shared", "target", "src_phase", "fw_phase", "res_phase",
    "cfg_debug", "cfg_release", "cfg_list", "proxy", "dep",
])}
APP_TARGET = "1A3DC1C12500D44A002CAA93"
PROJECT = "1A3DC1BA2500D44A002CAA93"
MAIN_GROUP = "1A3DC1B92500D44A002CAA93"
PRODUCTS = "1A3DC1C32500D44A002CAA93"
EMBED_PHASE = "1A3DC2042500D488002CAA93"
APP_CFGS = ["1A3DC1ED2500D44E002CAA93", "1A3DC1EE2500D44E002CAA93"]  # 本体の Debug / Release


def insert_before(marker, text):
    global s
    assert s.count(marker) == 1, marker
    s = s.replace(marker, text + marker)


def add_to_list(owner_pattern, list_name, item):
    """owner_pattern で始まるオブジェクトの list_name = ( ... ) の先頭に item を足す"""
    global s
    m = re.search(owner_pattern, s)
    assert m, owner_pattern
    start = s.index(f"{list_name} = (", m.end())
    end = start + len(f"{list_name} = (")
    s = s[:end] + f"\n\t\t\t\t{item}," + s[end:]


insert_before("/* End PBXBuildFile section */",
              f"\t\t{ID['appex_embed']} /* KoeWidget.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; "
              f"fileRef = {ID['appex_ref']} /* KoeWidget.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};\n")
insert_before("/* End PBXContainerItemProxy section */",
              f"\t\t{ID['proxy']} /* PBXContainerItemProxy */ = {{\n\t\t\tisa = PBXContainerItemProxy;\n"
              f"\t\t\tcontainerPortal = {PROJECT} /* Project object */;\n\t\t\tproxyType = 1;\n"
              f"\t\t\tremoteGlobalIDString = {ID['target']};\n\t\t\tremoteInfo = KoeWidget;\n\t\t}};\n")
insert_before("/* End PBXFileReference section */",
              f"\t\t{ID['appex_ref']} /* KoeWidget.appex */ = {{isa = PBXFileReference; explicitFileType = \"wrapper.app-extension\"; "
              f"includeInIndex = 0; path = KoeWidget.appex; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
insert_before("/* End PBXFileSystemSynchronizedRootGroup section */",
              f"\t\t{ID['grp_widget']} /* KoeWidget */ = {{isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {{}}; "
              f"explicitFolders = (); path = KoeWidget; sourceTree = \"<group>\"; }};\n"
              f"\t\t{ID['grp_shared']} /* KoeShared */ = {{isa = PBXFileSystemSynchronizedRootGroup; explicitFileTypes = {{}}; "
              f"explicitFolders = (); path = KoeShared; sourceTree = \"<group>\"; }};\n")
insert_before("/* End PBXFrameworksBuildPhase section */",
              f"\t\t{ID['fw_phase']} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
              f"\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
insert_before("/* End PBXResourcesBuildPhase section */",
              f"\t\t{ID['res_phase']} /* Resources */ = {{\n\t\t\tisa = PBXResourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
              f"\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
insert_before("/* End PBXSourcesBuildPhase section */",
              f"\t\t{ID['src_phase']} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n"
              f"\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
insert_before("/* End PBXTargetDependency section */",
              f"\t\t{ID['dep']} /* PBXTargetDependency */ = {{\n\t\t\tisa = PBXTargetDependency;\n"
              f"\t\t\ttarget = {ID['target']} /* KoeWidget */;\n\t\t\ttargetProxy = {ID['proxy']} /* PBXContainerItemProxy */;\n\t\t}};\n")
insert_before("/* End PBXNativeTarget section */",
              f"\t\t{ID['target']} /* KoeWidget */ = {{\n\t\t\tisa = PBXNativeTarget;\n"
              f"\t\t\tbuildConfigurationList = {ID['cfg_list']} /* Build configuration list for PBXNativeTarget \"KoeWidget\" */;\n"
              f"\t\t\tbuildPhases = (\n\t\t\t\t{ID['src_phase']} /* Sources */,\n\t\t\t\t{ID['fw_phase']} /* Frameworks */,\n"
              f"\t\t\t\t{ID['res_phase']} /* Resources */,\n\t\t\t);\n\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n"
              f"\t\t\tfileSystemSynchronizedGroups = (\n\t\t\t\t{ID['grp_widget']} /* KoeWidget */,\n\t\t\t\t{ID['grp_shared']} /* KoeShared */,\n\t\t\t);\n"
              f"\t\t\tname = KoeWidget;\n\t\t\tpackageProductDependencies = (\n\t\t\t);\n\t\t\tproductName = KoeWidget;\n"
              f"\t\t\tproductReference = {ID['appex_ref']} /* KoeWidget.appex */;\n"
              f"\t\t\tproductType = \"com.apple.product-type.app-extension\";\n\t\t}};\n")


def cfg(cid, name):
    return (f"\t\t{cid} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n"
            f"\t\t\t\tCODE_SIGN_ENTITLEMENTS = KoeWidgetSupport/KoeWidget.entitlements;\n\t\t\t\tCODE_SIGN_STYLE = Automatic;\n"
            f"\t\t\t\tCURRENT_PROJECT_VERSION = 1;\n\t\t\t\tDEVELOPMENT_TEAM = \"\";\n\t\t\t\tGENERATE_INFOPLIST_FILE = NO;\n"
            f"\t\t\t\tINFOPLIST_FILE = KoeWidgetSupport/Info.plist;\n\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 18.0;\n"
            f"\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (\n\t\t\t\t\t\"$(inherited)\",\n\t\t\t\t\t\"@executable_path/Frameworks\",\n"
            f"\t\t\t\t\t\"@executable_path/../../Frameworks\",\n\t\t\t\t);\n\t\t\t\tMARKETING_VERSION = 3.1.2;\n"
            f"\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.yasuya.koekb.widget;\n\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";\n"
            f"\t\t\t\tSKIP_INSTALL = YES;\n\t\t\t\tSWIFT_VERSION = 5.0;\n\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";\n"
            f"\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n")


insert_before("/* End XCBuildConfiguration section */", cfg(ID["cfg_debug"], "Debug") + cfg(ID["cfg_release"], "Release"))
insert_before("/* End XCConfigurationList section */",
              f"\t\t{ID['cfg_list']} /* Build configuration list for PBXNativeTarget \"KoeWidget\" */ = {{\n"
              f"\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{ID['cfg_debug']} /* Debug */,\n"
              f"\t\t\t\t{ID['cfg_release']} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n"
              f"\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")

# 既存のオブジェクトにつなぐ
add_to_list(rf"\t\t{EMBED_PHASE} /\* Embed Foundation Extensions \*/ = {{", "files",
            f"{ID['appex_embed']} /* KoeWidget.appex in Embed Foundation Extensions */")
add_to_list(rf"\t\t{PRODUCTS} /\* Products \*/ = {{", "children", f"{ID['appex_ref']} /* KoeWidget.appex */")
add_to_list(rf"\t\t{MAIN_GROUP} = {{", "children", f"{ID['grp_shared']} /* KoeShared */")
add_to_list(rf"\t\t{MAIN_GROUP} = {{", "children", f"{ID['grp_widget']} /* KoeWidget */")
add_to_list(r"isa = PBXProject;", "targets", f"{ID['target']} /* KoeWidget */")
add_to_list(rf"\t\t{APP_TARGET} /\* azooKey \*/ = {{\n\t\t\tisa = PBXNativeTarget;", "dependencies",
            f"{ID['dep']} /* PBXTargetDependency */")
add_to_list(rf"\t\t{APP_TARGET} /\* azooKey \*/ = {{\n\t\t\tisa = PBXNativeTarget;", "fileSystemSynchronizedGroups",
            f"{ID['grp_shared']} /* KoeShared */")

# 本体: KoeShared の停止ボタンが本体の録音を止められるように KOE_APP を立てる。AudioRecordingIntent のため iOS 18 以上
for c in APP_CFGS:
    m = re.search(rf"\t\t{c} /\* (Debug|Release) \*/ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n", s)
    assert m, c
    block_end = s.index("\t\t\t};", m.end())
    block = s[m.end():block_end]
    assert "PRODUCT_BUNDLE_IDENTIFIER = com.yasuya.koekb;" in block, c
    block = block.replace("IPHONEOS_DEPLOYMENT_TARGET = 17.6;", "IPHONEOS_DEPLOYMENT_TARGET = 18.0;")
    block = "\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = \"$(inherited) KOE_APP\";\n" + block
    s = s[:m.end()] + block + s[block_end:]

open(P, "w", encoding="utf-8").write(s)
print("patched")
