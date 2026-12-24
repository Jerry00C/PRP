#!/usr/bin/env python3
"""Register added Swift files/resources without rewriting Xcode signing settings."""
from pathlib import Path
import hashlib,re
root=Path(__file__).resolve().parents[1]
p=root/'PRP.xcodeproj/project.pbxproj';s=p.read_text()
def uid(k):return hashlib.sha256(k.encode()).hexdigest()[:24].upper()
def add(entry,phase,build,folder,ref):
 global s
 s=s.replace('objects = {','objects = {\n'+entry,1)
 m=re.search(r'\b'+uid(phase+':'+folder)+r'(?: /\*.*?\*/)? = \{',s);assert m
 pos=s.index('files = (',m.end())+len('files = (');s=s[:pos]+build+','+s[pos:]
 m=re.search(r'\b'+uid('group:'+folder)+r'(?: /\*.*?\*/)? = \{',s)
 if m:
  pos=s.index('children = (',m.end())+len('children = (');s=s[:pos]+ref+','+s[pos:]
for folder in ['PRP','PRPWidget']:
 for path in sorted((root/folder).rglob('*.swift')):
  rel=str(path.relative_to(root));ref=uid(rel);build=uid('build:'+rel)
  if ref in s:continue
  add(f'{ref} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{rel}"; sourceTree = SOURCE_ROOT; }};\n{build} = {{isa = PBXBuildFile; fileRef = {ref}; }};\n','sources',build,folder,ref)
 if folder in ['PRP']:
  ref=uid('v2-example:'+folder);build=uid('v2-example-build:'+folder)
  if ref not in s:add(f'{ref} = {{isa = PBXFileReference; lastKnownFileType = text.json; path = "Contracts/prp_plan.v2.first_import.example.json"; sourceTree = SOURCE_ROOT; }};\n{build} = {{isa = PBXBuildFile; fileRef = {ref}; }};\n','resources',build,folder,ref)
p.write_text(s)
