#!/usr/bin/env python3
"""Regenerate the dependency-free Xcode project after adding source files."""
from pathlib import Path
import hashlib

root = Path(__file__).resolve().parent.parent
objects = []
def uid(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
def obj(name, text):
    objects.append(f'\t\t{uid(name)} = {{ {text} }};')
    return uid(name)
def array(items): return '(' + ', '.join(items) + (',' if items else '') + ')'

targets = [('Amber', 'com.apple.product-type.application', 'app'), ('AmberTests', 'com.apple.product-type.bundle.unit-test', 'xctest'), ('AmberUITests', 'com.apple.product-type.bundle.ui-testing', 'xctest')]
groups, products = [], []
for name, product_type, ext in targets:
    files, sources, resources = [], [], []
    for path in sorted((root / name).rglob('*')):
        if path.suffix not in ('.swift', '.xcassets', '.icon', '.xcprivacy', '.storekit') or any(p.suffix in ('.xcassets', '.icon') for p in path.parents): continue
        rel = str(path.relative_to(root))
        kind = {'.swift':'sourcecode.swift', '.xcassets':'folder.assetcatalog', '.icon':'folder.iconcomposer.icon', '.xcprivacy':'text.xml', '.storekit':'text'}[path.suffix]
        files.append(obj(rel, f'isa = PBXFileReference; lastKnownFileType = {kind}; path = "{rel}"; sourceTree = SOURCE_ROOT;'))
        ref = obj('build:'+rel, f'isa = PBXBuildFile; fileRef = {uid(rel)};')
        (sources if path.suffix == '.swift' else resources).append(ref)
    groups.append(obj('group:'+name, f'isa = PBXGroup; children = {array(files)}; name = {name}; sourceTree = "<group>";'))
    products.append(obj('product:'+name, f'isa = PBXFileReference; explicitFileType = {"wrapper.application" if ext == "app" else "wrapper.cfbundle"}; path = {name}.{ext}; sourceTree = BUILT_PRODUCTS_DIR;'))
    phases = []
    for phase, refs in [('Sources', sources), ('Frameworks', []), ('Resources', resources)]:
        phases.append(obj(name+phase, f'isa = PBX{phase}BuildPhase; buildActionMask = 2147483647; files = {array(refs)}; runOnlyForDeploymentPostprocessing = 0;'))
    configs = []
    for config in ['Debug', 'Release']:
        settings = {'PRODUCT_NAME':'"$(TARGET_NAME)"', 'PRODUCT_BUNDLE_IDENTIFIER': {"Amber": "com.richardpicot.amber", "AmberTests": "com.richardpicot.amber.tests", "AmberUITests": "com.richardpicot.amber.uitests"}[name], 'SWIFT_VERSION':'5.0', 'IPHONEOS_DEPLOYMENT_TARGET':'26.0', 'TARGETED_DEVICE_FAMILY':'"1,2"', 'SDKROOT':'iphoneos', 'CODE_SIGN_STYLE':'Automatic', 'GENERATE_INFOPLIST_FILE':'YES', 'SWIFT_EMIT_LOC_STRINGS':'YES'}
        if name == 'Amber':
            settings.update({'INFOPLIST_FILE':'Amber/Resources/Info.plist', 'ASSETCATALOG_COMPILER_APPICON_NAME':'AppIcon', 'CURRENT_PROJECT_VERSION':'1', 'MARKETING_VERSION':'0.1.0', 'INFOPLIST_KEY_CFBundleDisplayName':'Amber', 'SUPPORTS_MACCATALYST':'NO', 'SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD':'NO'})
        elif name == 'AmberTests':
            settings.update({'TEST_HOST':'"$(BUILT_PRODUCTS_DIR)/Amber.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Amber"', 'BUNDLE_LOADER':'"$(TEST_HOST)"'})
        else: settings['TEST_TARGET_NAME'] = 'Amber'
        configs.append(obj(name+config, 'isa = XCBuildConfiguration; buildSettings = { ' + ' '.join(f'{k} = {v};' for k,v in settings.items()) + f' }}; name = {config};'))
    config_list = obj(name+'ConfigList', f'isa = XCConfigurationList; buildConfigurations = {array(configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    deps = []
    if name != 'Amber':
        proxy = obj(name+'proxy', f'isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {uid("target:Amber")}; remoteInfo = Amber;')
        deps.append(obj(name+'dependency', f'isa = PBXTargetDependency; target = {uid("target:Amber")}; targetProxy = {proxy};'))
    obj('target:'+name, f'isa = PBXNativeTarget; buildConfigurationList = {config_list}; buildPhases = {array(phases)}; buildRules = (); dependencies = {array(deps)}; name = {name}; productName = {name}; productReference = {uid("product:"+name)}; productType = "{product_type}";')
products_group = obj('products', f'isa = PBXGroup; children = {array(products)}; name = Products; sourceTree = "<group>";')
main_group = obj('main', f'isa = PBXGroup; children = {array(groups+[products_group])}; sourceTree = "<group>";')
configs = []
for config in ['Debug','Release']:
    settings = {'CLANG_ENABLE_MODULES':'YES','CLANG_ENABLE_OBJC_ARC':'YES','ENABLE_USER_SCRIPT_SANDBOXING':'YES','SWIFT_STRICT_CONCURRENCY':'targeted','GCC_C_LANGUAGE_STANDARD':'gnu17','CLANG_CXX_LANGUAGE_STANDARD':'"gnu++20"'}
    if config == 'Debug': settings.update({'SWIFT_OPTIMIZATION_LEVEL':'"-Onone"','ENABLE_TESTABILITY':'YES','GCC_PREPROCESSOR_DEFINITIONS':'("DEBUG=1", "$(inherited)")','SWIFT_ACTIVE_COMPILATION_CONDITIONS':'"DEBUG $(inherited)"','DEBUG_INFORMATION_FORMAT':'dwarf','ONLY_ACTIVE_ARCH':'YES'})
    else: settings.update({'SWIFT_COMPILATION_MODE':'wholemodule','DEBUG_INFORMATION_FORMAT':'"dwarf-with-dsym"'})
    configs.append(obj('project'+config, 'isa = XCBuildConfiguration; buildSettings = { '+' '.join(f'{k} = {v};' for k,v in settings.items())+f' }}; name = {config};'))
config_list = obj('projectConfigList', f'isa = XCConfigurationList; buildConfigurations = {array(configs)}; defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
obj('project', f'isa = PBXProject; attributes = {{ BuildIndependentTargetsInParallel = YES; LastUpgradeCheck = 1600; }}; buildConfigurationList = {config_list}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base); mainGroup = {main_group}; productRefGroup = {products_group}; projectDirPath = ""; projectRoot = ""; targets = {array([uid("target:"+n) for n,_,_ in targets])};')
(root/'Amber.xcodeproj/project.pbxproj').write_text('// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {};\n\tobjectVersion = 56;\n\tobjects = {\n'+'\n'.join(objects)+'\n\t};\n\trootObject = '+uid('project')+';\n}\n')
def ref(name): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid("target:"+name)}" BuildableName="{name}.{ "app" if name == "Amber" else "xctest" }" BlueprintName="{name}" ReferencedContainer="container:Amber.xcodeproj"/>'
scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref('Amber')}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO">{ref('AmberTests')}</TestableReference><TestableReference skipped="NO">{ref('AmberUITests')}</TestableReference></Testables></TestAction>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref('Amber')}</BuildableProductRunnable><StoreKitConfigurationFileReference identifier="../../AmberTests/Amber.storekit"/></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref('Amber')}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>'''
(root/'Amber.xcodeproj/xcshareddata/xcschemes/Amber.xcscheme').write_text(scheme)
