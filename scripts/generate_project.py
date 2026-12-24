#!/usr/bin/env python3
"""Rebuild the checked-in Xcode project using Python's standard library."""
from pathlib import Path
import hashlib
root=Path(__file__).resolve().parents[1]
def uid(s): return hashlib.sha256(s.encode()).hexdigest()[:24].upper()
def q(s): return '"'+str(s).replace('"','\\"')+'"'
objects={}
def obj(key,body):
    i=uid(key); objects[i]=body; return i
products=[]; targets=[]; groups=[]
for name,folder,kind in [('PRP','PRP','application'),('PRPTests','PRPTests','bundle.unit-test'),('PRPUITests','PRPUITests','bundle.ui-testing')]:
    refs=[]; builds=[]
    for p in sorted((root/folder).rglob('*.swift')):
        rel=str(p.relative_to(root)); f=obj(rel,'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = '+q(rel)+'; sourceTree = SOURCE_ROOT;'); refs.append(f)
        builds.append(obj('build:'+rel,f'isa = PBXBuildFile; fileRef = {f};'))
    groups.append(obj('group:'+name,'isa = PBXGroup; name = '+name+'; children = ('+','.join(refs)+'); sourceTree = "<group>";'))
    ext='app' if name=='PRP' else 'xctest'
    product=obj('product:'+name,f'isa = PBXFileReference; explicitFileType = {"wrapper.application" if name=="PRP" else "wrapper.cfbundle"}; path = {name}.{ext}; sourceTree = BUILT_PRODUCTS_DIR;'); products.append(product)
    src=obj('sources:'+name,'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ('+','.join(builds)+'); runOnlyForDeploymentPostprocessing = 0;')
    frameworks=obj('frameworks:'+name,'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
    configs=[]
    for mode in ['Debug','Release']:
        settings={'PRODUCT_NAME':'$(TARGET_NAME)','PRODUCT_BUNDLE_IDENTIFIER':'com.personal.prp'+('' if name=='PRP' else '.'+name),'GENERATE_INFOPLIST_FILE':'YES','SWIFT_VERSION':'5.0','IPHONEOS_DEPLOYMENT_TARGET':'16.0','TARGETED_DEVICE_FAMILY':'1','SDKROOT':'iphoneos','CODE_SIGN_STYLE':'Automatic','SWIFT_OPTIMIZATION_LEVEL':'-Onone' if mode=='Debug' else '-O','OTHER_LDFLAGS':'$(inherited) -lsqlite3','ENABLE_TESTABILITY':'YES' if mode=='Debug' else 'NO','SWIFT_ACTIVE_COMPILATION_CONDITIONS':'DEBUG' if mode=='Debug' else ''}
        if name=='PRP': settings.update(INFOPLIST_KEY_UILaunchScreen_Generation='YES',INFOPLIST_KEY_UIApplicationSceneManifest_Generation='YES',INFOPLIST_KEY_CFBundleDisplayName='PRP',MARKETING_VERSION='1.0',CURRENT_PROJECT_VERSION='1')
        elif name=='PRPTests': settings.update(TEST_HOST='$(BUILT_PRODUCTS_DIR)/PRP.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/PRP',BUNDLE_LOADER='$(TEST_HOST)')
        else: settings['TEST_TARGET_NAME']='PRP'
        configs.append(obj(name+mode,'isa = XCBuildConfiguration; name = '+mode+'; buildSettings = {'+''.join(k+' = '+q(v)+';' for k,v in settings.items())+'};'))
    resourceBuilds=[]
    resources=obj('resources:'+name,'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ('+','.join(resourceBuilds)+'); runOnlyForDeploymentPostprocessing = 0;')
    cfg=obj('configs:'+name,'isa = XCConfigurationList; buildConfigurations = ('+','.join(configs)+'); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
    deps=[]
    if name!='PRP':
        proxy=obj('proxy:'+name,f'isa = PBXContainerItemProxy; containerPortal = {uid("project")}; proxyType = 1; remoteGlobalIDString = {uid("target:PRP")}; remoteInfo = PRP;')
        deps=[obj('dep:'+name,f'isa = PBXTargetDependency; target = {uid("target:PRP")}; targetProxy = {proxy};')]
    targets.append(obj('target:'+name,f'isa = PBXNativeTarget; buildConfigurationList = {cfg}; buildPhases = ({src},{frameworks},{resources}); buildRules = (); dependencies = ({",".join(deps)}); name = {name}; productName = {name}; productReference = {product}; productType = "com.apple.product-type.{kind}";'))
pg=obj('products','isa = PBXGroup; name = Products; children = ('+','.join(products)+'); sourceTree = "<group>";')
mg=obj('main','isa = PBXGroup; children = ('+','.join(groups+[pg])+'); sourceTree = "<group>";')
pc=[]
for mode in ['Debug','Release']:
    pc.append(obj('project'+mode,'isa = XCBuildConfiguration; name = '+mode+'; buildSettings = { CLANG_ENABLE_MODULES = YES; };'))
cl=obj('projectconfigs','isa = XCConfigurationList; buildConfigurations = ('+','.join(pc)+'); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
pr=obj('project',f'isa = PBXProject; attributes = {{ LastUpgradeCheck = 1600; }}; buildConfigurationList = {cl}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; knownRegions = (en,Base); mainGroup = {mg}; productRefGroup = {pg}; projectDirPath = ""; projectRoot = ""; targets = ({",".join(targets)});')
p=root/'PRP.xcodeproj'; (p/'xcshareddata/xcschemes').mkdir(parents=True,exist_ok=True)
(p/'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n'+ '\n'.join(i+' = { '+b+' };' for i,b in objects.items())+'\n}; rootObject = '+pr+'; }\n')
def ref(name): return f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid("target:"+name)}" BuildableName="{name}.{"app" if name=="PRP" else "xctest"}" BlueprintName="{name}" ReferencedContainer="container:PRP.xcodeproj"/>'
(p/'xcshareddata/xcschemes/PRP.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref('PRP')}</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables>{''.join('<TestableReference skipped="NO">'+ref(n)+'</TestableReference>' for n in ['PRPTests','PRPUITests'])}</Testables></TestAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref('PRP')}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref('PRP')}</BuildableProductRunnable></ProfileAction><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
