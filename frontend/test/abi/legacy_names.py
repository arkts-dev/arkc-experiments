#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Find retired language prefixes without matching AST, async, JSON or fixtures."""
import argparse
import pathlib
import re

# These are ordinary compiler vocabulary or external sanitizer macros, not languages.
VOCABULARY = ("ASYNC", "ASSERT", "ASSIGN", "ASCII", "ASAN", "ASM", "ASSEMBL", "ASHR", "JSON")
# This diagnostic describes the ArkTS 'as const' expression, not AssemblyScript.
CORE_NAMES = {"AS_CONST_USAGE"}
# Host shared-library filename macros are required by native compiler plugins.
NATIVE_LIBRARY_NAMES = {"DYNAMIC_LIBRARY_PREFIX", "DYNAMIC_LIBRARY_SUFFIX"}
PROTOCOL = re.compile(r"std[./]interop[./]js[./]JSValue|\$jscall|\$jsnew|\$dynmodule")
ANY_INSTRUCTION = re.compile(r"\bAny(?:Ldby|Stby|Call|Isinstance)[A-Za-z_0-9]*\b")
NON_CODE = re.compile(
    r'R"(?P<delimiter>[^ ()\\\t\r\n]{0,16})\([\s\S]*?\)(?P=delimiter)"'
    r'|"(?:\\[\s\S]|[^"\\])*"|\'(?:\\[\s\S]|[^\'\\])*\'|//[^\n]*|/\*[\s\S]*?\*/'
)
RETIRED_TYPES = {'ArrayType', 'StringLiteralType', 'EnumType', 'ObjectType', 'VoidType', 'BigintType', 'BooleanLiteralType', 'TypeReference', 'NonPrimitiveType', 'BigintLiteralType', 'UndefinedType', 'TypeParameter', 'NullType', 'UnknownType', 'AnyType', 'EnumLiteralType', 'NumberLiteralType', 'NeverType', 'StringType', 'UnionType', 'NumberType', 'BooleanType'}
RETIRED_TYPE_FLAGS = {'TYPE_PARAMETER', 'UNION', 'NUMBER', 'UNKNOWN', 'NUMBER_LIKE', 'ENUM_LITERAL', 'ANY_OR_UNKNOWN', 'LITERAL', 'VALID_ARITHMETIC_TYPE', 'TYPE_REFERENCE', 'PRIMITIVE_OR_ANY', 'STRING', 'BOOLEAN_LIKE', 'BIGINT', 'INTERSECTION', 'ARRAY', 'ANY_OR_VOID', 'NULL_TYPE', 'BOOLEAN', 'POSSIBLY_FALSY', 'OBJECT', 'STRING_LIKE', 'UNIT', 'INDEX', 'BIGINT_LIKE', 'ENUM', 'BOOLEAN_LITERAL', 'NUMBER_LITERAL', 'UNION_OR_INTERSECTION', 'SYMBOL', 'UNDEFINED', 'DEFINITELY_FALSY', 'VOID_LIKE', 'NEVER', 'BIGINT_LITERAL', 'STRING_LITERAL', 'INDEX_ACCESS', 'VOID', 'NON_PRIMITIVE', 'PRIMITIVE', 'ANY'}
RETIRED_PREDICATES = {"TypeIs" + name for name in RETIRED_TYPES}
SERVICE_SUFFIXES = ("Checker", "Parser", "Binder", "Analyzer", "Gen", "Compiler", "Emitter", "FunctionEmitter", "Lexer", "LReference", "Keywords", "Function")
RETIRED_SERVICES = {"ETS" + name for name in SERVICE_SUFFIXES}
RETIRED_SERVICES.update("Typed" + name for name in ("Parser", "Binder"))
RETIRED_SERVICES.update(("Static" + "RegSpiller", "ScopeInit" + "Typed", "InitScopesPhase" + "ETS", "Parser" + "Impl", "Var" + "Binder"))
SERVICE_NAME = re.compile(r"\b(?:" + "|".join(sorted(RETIRED_SERVICES)) + r")\b")

IDENTIFIER = re.compile(r"\b(?:AS|JS)[A-Za-z_0-9]+\b")
REMNANT = re.compile(r"\b[A-Za-z_0-9]*(?:dynamic|gradual|gradula|JSValue|JSCall|JSNew|BUILTIN_JS)[A-Za-z_0-9]*\b", re.I)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=pathlib.Path, required=True)
    parser.add_argument("--generated-keywords", type=pathlib.Path)
    args = parser.parse_args()
    files = sorted(p for p in args.source.rglob("*") if p.suffix in (".cpp", ".h"))
    if args.generated_keywords:
        generated = args.generated_keywords.parent
        files.extend(sorted(p for p in generated.rglob("*") if p.suffix in (".cpp", ".h")))
    failures = []
    # Concrete ETS-only types now use the unprefixed names.
    global RETIRED_TYPES, RETIRED_PREDICATES, RETIRED_TYPE_FLAGS
    RETIRED_TYPES = set()
    RETIRED_PREDICATES = set()
    RETIRED_TYPE_FLAGS = set()
    if (args.source / "util/language.h").exists():
        failures.append("Retired frontend Language header is present")
    if (args.source / "linter").exists():
        failures.append("Retired frontend/linter directory is present")
    for path in files:
        text = path.read_text()
        # Published C API names may retain ABI compatibility spellings.
        public_api = args.source / "public"
        if not path.is_relative_to(public_api):
            if any(re.match(re.escape(name.lower()) + r"(?:[._-]|(?:helpers|unreachable|unrechable|annotations|classes|enums|expressions|namespaces|statements|types|templates)[._-]|$)", path.name.lower()) for name in RETIRED_SERVICES):
                failures.append(f"{path}: retired service filename")
            for match in SERVICE_NAME.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                failures.append(f"{path}:{line}: retired service API: {match.group()}")
        for match in PROTOCOL.finditer(text):
            line = text.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired interop protocol: {match.group()}")
        if not path.is_relative_to(args.source / "public"):
            for match in re.finditer(r"\b(?:class|struct|enum\s+class)\s+" + "ETS" + r"\w+", text):
                failures.append(f"{path}: language-prefixed declaration: {match.group()}")
        source = NON_CODE.sub(lambda match: "\n" * match.group().count("\n"), text)
        for match in re.finditer(r"\b[A-Za-z_]\w*\b", source):
            name = match.group()
            if ((name in RETIRED_TYPES and path.name == "typeMapping.h")
                    or name in RETIRED_PREDICATES
                    or name in {"ProgramAllocator", "PhaseForProgramsWithBodies_LEGACY"}):
                line = source.count("\n", 0, match.start()) + 1
                failures.append(f"{path}:{line}: retired type or API: {name}")
        for match in re.finditer(r"\bTypeFlag::(\w+)", source):
            if match.group(1) in RETIRED_TYPE_FLAGS:
                line = source.count("\n", 0, match.start()) + 1
                failures.append(f"{path}:{line}: retired type flag: {match.group(1)}")
        for match in re.finditer(r"\b(?:Language|Es2pandaLanguage|ToLanguage)\b", source):
            line = source.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired language state: {match.group()}")
        for match in ANY_INSTRUCTION.finditer(source):
            line = source.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired any instruction: {match.group()}")
        for match in REMNANT.finditer(source):
            if match.group() in NATIVE_LIBRARY_NAMES:
                continue
            line = source.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired implementation: {match.group()}")
        for match in IDENTIFIER.finditer(source):
            name = match.group()
            ast_name = name.startswith("AST") and (len(name) == 3 or name[3].isupper() or name[3] == "_")
            if ast_name or name.startswith(VOCABULARY) or name in CORE_NAMES:
                continue
            line = source.count("\n", 0, match.start()) + 1
            failures.append(f"{path}:{line}: retired language prefix: {name}")
    if failures:
        raise SystemExit("\n".join(failures))
    print(f"Legacy language name check passed ({len(files)} C++ source/header files).")


if __name__ == "__main__":
    main()
