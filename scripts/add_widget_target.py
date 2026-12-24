#!/usr/bin/env python3
"""Adds the PRPWidget extension, the App icon catalog, the App Group entitlements and the prp:// Info.plist to the
checked-in Xcode project (icons/icon_pkg/README.md). Idempotent: running it again changes nothing.
Object ids use the same scheme as generate_project.py / sync_project_sources.py (sha256 of a key), so
sync_project_sources.py can register new PRPWidget/*.swift files later."""
from pathlib import Path
import hashlib, re

root = Path(__file__).resolve().parents[1]
p = root / 'PRP.xcodeproj/project.pbxproj'
s = p.read_text()

def uid(k): return hashlib.sha256(k.encode()).hexdigest()[:24].upper()

if uid('target:PRPWidget') in s:
    print('PRPWidget already in the project'); raise SystemExit

def q(v): return '"' + str(v).replace('"', '\\"') + '"'

def block(obj_id):
    """(start, end) of an object's `{ … }` body."""
    m = re.search(r'\n\t\t' + obj_id + r'(?: /\*.*?\*/)? = \{', s)
    assert m, obj_id
    depth, i = 0, m.end() - 1
    while True:
        if s[i] == '{': depth += 1
        elif s[i] == '}':
            depth -= 1
            if depth == 0: return m.start(), i
        i += 1

def append_to_list(obj_id, key, items):
    """Adds ids to a `key = ( … );` list inside an object (creating the list if missing)."""
    global s
    a, b = block(obj_id)
    body = s[a:b]
    m = re.search(r'\b' + key + r' = \(', body)
    if m:
        pos = a + m.end()
        s = s[:pos] + ''.join(f'\n\t\t\t\t{x},' for x in items) + s[pos:]
    else:
        s = s[:b] + f'\t{key} = (' + ''.join(f'{x},' for x in items) + ');\n\t\t' + s[b:]

def set_settings(config_id, settings):
    global s
    a, b = block(config_id)
    m = re.search(r'buildSettings = \{', s[a:b])
    pos = a + m.end()
    s = s[:pos] + ''.join(f'\n\t\t\t\t{k} = {q(v)};' for k, v in settings.items() if f'\t{k} = ' not in s[a:b]) + s[pos:]

def first_id(pattern):
    m = re.search(pattern, s, re.S)
    assert m, pattern
    return m.group(1)

objects = []
def obj(key, body):
    i = uid(key); objects.append(f'\t\t{i} = {{{body}}};'); return i

# Existing objects
project = first_id(r'rootObject = (\w+)')
app = first_id(r'\n\t\t(\w+) /\* PRP \*/ = \{\s*isa = PBXNativeTarget;')
a, b = block(app)
app_body = s[a:b]
app_configs = re.search(r'buildConfigurationList = (\w+)', app_body).group(1)
app_frameworks = re.search(r'(\w+) /\* Frameworks \*/', app_body).group(1)
app_resources = re.search(r'(\w+) /\* Resources \*/', app_body).group(1)
ca, cb = block(app_configs)
app_config_ids = re.findall(r'(\w+) /\* (?:Debug|Release) \*/', s[ca:cb])
pa, pb = block(project)
main_group = re.search(r'mainGroup = (\w+)', s[pa:pb]).group(1)
products_group = re.search(r'productRefGroup = (\w+)', s[pa:pb]).group(1)
app_group = uid('group:PRP')

# Files of the extension
swift = sorted((root / 'PRPWidget').rglob('*.swift'))
refs, builds = [], []
for f in swift:
    rel = str(f.relative_to(root))
    refs.append(obj(rel, f'isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {q(rel)}; sourceTree = SOURCE_ROOT;'))
    builds.append(obj('build:' + rel, f'isa = PBXBuildFile; fileRef = {refs[-1]};'))
plist = obj('PRPWidget/Info.plist', 'isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "PRPWidget/Info.plist"; sourceTree = SOURCE_ROOT;')
ent = obj('PRPWidget/PRPWidget.entitlements', 'isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = "PRPWidget/PRPWidget.entitlements"; sourceTree = SOURCE_ROOT;')
obj('group:PRPWidget', 'isa = PBXGroup; name = PRPWidget; children = (' + ','.join(refs + [plist, ent]) + '); sourceTree = "<group>";')
product = obj('product:PRPWidget', 'isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = PRPWidget.appex; sourceTree = BUILT_PRODUCTS_DIR;')

# App files: icon catalog (resource), Info.plist and entitlements (settings only)
assets = obj('PRP/Assets.xcassets', 'isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = "PRP/Assets.xcassets"; sourceTree = SOURCE_ROOT;')
assets_build = obj('build:PRP/Assets.xcassets', f'isa = PBXBuildFile; fileRef = {assets};')
app_plist = obj('PRP/Info.plist', 'isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = "PRP/Info.plist"; sourceTree = SOURCE_ROOT;')
app_ent = obj('PRP/PRP.entitlements', 'isa = PBXFileReference; lastKnownFileType = text.plist.entitlements; path = "PRP/PRP.entitlements"; sourceTree = SOURCE_ROOT;')

# Package PRPWidget: the widget links PRPWidgetUI; the App links PRPWidgetModel + PRPWidgetBuilder
pkg = obj('package:PRPWidget', 'isa = XCLocalSwiftPackageReference; relativePath = Packages/PRPWidget;')
ui_dep = obj('productdep:PRPWidgetUI', 'isa = XCSwiftPackageProductDependency; productName = PRPWidgetUI;')
model_dep = obj('productdep:PRPWidgetModel', 'isa = XCSwiftPackageProductDependency; productName = PRPWidgetModel;')
builder_dep = obj('productdep:PRPWidgetBuilder', 'isa = XCSwiftPackageProductDependency; productName = PRPWidgetBuilder;')
ui_build = obj('pkgbuild:PRPWidgetUI', f'isa = PBXBuildFile; productRef = {ui_dep};')
model_build = obj('pkgbuild:PRPWidgetModel', f'isa = PBXBuildFile; productRef = {model_dep};')
builder_build = obj('pkgbuild:PRPWidgetBuilder', f'isa = PBXBuildFile; productRef = {builder_dep};')

# The extension target
src = obj('sources:PRPWidget', 'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (' + ','.join(builds) + '); runOnlyForDeploymentPostprocessing = 0;')
fw = obj('frameworks:PRPWidget', f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({ui_build}); runOnlyForDeploymentPostprocessing = 0;')
res = obj('resources:PRPWidget', 'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0;')
configs = []
for mode in ['Debug', 'Release']:
    st = {'CODE_SIGN_ENTITLEMENTS': 'PRPWidget/PRPWidget.entitlements', 'CODE_SIGN_STYLE': 'Automatic', 'CURRENT_PROJECT_VERSION': '1',
          'DEVELOPMENT_TEAM': 'G67CF929DJ', 'GENERATE_INFOPLIST_FILE': 'YES', 'INFOPLIST_FILE': 'PRPWidget/Info.plist',
          'INFOPLIST_KEY_CFBundleDisplayName': 'PRP', 'IPHONEOS_DEPLOYMENT_TARGET': '17.0',
          'LD_RUNPATH_SEARCH_PATHS': '$(inherited) @executable_path/Frameworks @executable_path/../../Frameworks',
          'MARKETING_VERSION': '1.0', 'PRODUCT_BUNDLE_IDENTIFIER': 'com.personal.prp.PRPWidget', 'PRODUCT_NAME': '$(TARGET_NAME)',
          'SDKROOT': 'iphoneos', 'SKIP_INSTALL': 'YES', 'SWIFT_VERSION': '5.0', 'TARGETED_DEVICE_FAMILY': '1',
          'SWIFT_OPTIMIZATION_LEVEL': '-Onone' if mode == 'Debug' else '-O',
          'SWIFT_ACTIVE_COMPILATION_CONDITIONS': 'DEBUG' if mode == 'Debug' else ''}
    configs.append(obj('PRPWidget' + mode, 'isa = XCBuildConfiguration; name = ' + mode + '; buildSettings = {' + ''.join(f'{k} = {q(v)};' for k, v in st.items()) + '};'))
cfg = obj('configs:PRPWidget', 'isa = XCConfigurationList; buildConfigurations = (' + ','.join(configs) + '); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
target = obj('target:PRPWidget', f'isa = PBXNativeTarget; buildConfigurationList = {cfg}; buildPhases = ({src},{fw},{res}); buildRules = (); dependencies = (); '
             f'name = PRPWidget; packageProductDependencies = ({ui_dep}); productName = PRPWidget; productReference = {product}; '
             'productType = "com.apple.product-type.app-extension";')

# The App embeds and depends on it
embed_build = obj('embed:PRPWidget', f'isa = PBXBuildFile; fileRef = {product}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }};')
embed = obj('embedphase:PRP', f'isa = PBXCopyFilesBuildPhase; buildActionMask = 2147483647; dstPath = ""; dstSubfolderSpec = 13; files = ({embed_build}); '
            'name = "Embed Foundation Extensions"; runOnlyForDeploymentPostprocessing = 0;')
proxy = obj('proxy:PRPWidget', f'isa = PBXContainerItemProxy; containerPortal = {project}; proxyType = 1; remoteGlobalIDString = {target}; remoteInfo = PRPWidget;')
dep = obj('dep:PRPWidget', f'isa = PBXTargetDependency; target = {target}; targetProxy = {proxy};')

s = s.replace('objects = {', 'objects = {\n' + '\n'.join(objects), 1)
append_to_list(project, 'targets', [target])
append_to_list(project, 'packageReferences', [pkg])
append_to_list(main_group, 'children', [uid('group:PRPWidget')])
append_to_list(products_group, 'children', [product])
append_to_list(app, 'buildPhases', [embed])
append_to_list(app, 'dependencies', [dep])
append_to_list(app, 'packageProductDependencies', [model_dep, builder_dep])
append_to_list(app_frameworks, 'files', [model_build, builder_build])
append_to_list(app_resources, 'files', [assets_build])
if app_group in s: append_to_list(app_group, 'children', [assets, app_plist, app_ent])
for c in app_config_ids:
    set_settings(c, {'ASSETCATALOG_COMPILER_APPICON_NAME': 'AppIcon', 'CODE_SIGN_ENTITLEMENTS': 'PRP/PRP.entitlements',
                     'INFOPLIST_FILE': 'PRP/Info.plist'})
p.write_text(s)
print('added PRPWidget, icon catalog, entitlements, Info.plist')
