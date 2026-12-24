#!/usr/bin/env python3
from pathlib import Path
import json
from jsonschema import Draft202012Validator,FormatChecker
root=Path(__file__).resolve().parents[1]/'Contracts'
for p in root.glob('*.schema.json'):
    schema=json.loads(p.read_text());Draft202012Validator.check_schema(schema)
    fixture=root/(p.name.replace('.schema','').replace('prp_','sample_'))
    if fixture.exists():Draft202012Validator(schema,format_checker=FormatChecker()).validate(json.loads(fixture.read_text()))
    print('PASS',p.name)

example=root/'prp_plan.first_import.example.json'
schema=json.loads((root/'prp_plan.schema.json').read_text())
Draft202012Validator(schema,format_checker=FormatChecker()).validate(json.loads(example.read_text()))
print('PASS',example.name)

example=root/'prp_plan.v2.first_import.example.json'
schema=json.loads((root/'prp_plan.v2.schema.json').read_text())
Draft202012Validator(schema,format_checker=FormatChecker()).validate(json.loads(example.read_text()))
print('PASS',example.name)
