/**
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "ir/astDump.h"
#include "ir/astNode.h"
#include "ir/srcDump.h"
#include "primitiveType.h"

#include "checker/checker.h"

namespace ark::es2panda::ir {
void PrimitiveType::TransformChildren([[maybe_unused]] const NodeTransformer &cb,
                                      [[maybe_unused]] std::string_view const transformationName)
{
    TransformAnnotations(cb, transformationName);
}

void PrimitiveType::Iterate(const NodeTraverser &cb) const
{
    IterateAnnotations(cb);
}

void PrimitiveType::Dump(ir::AstDumper *dumper) const
{
    dumper->Add({{"type", "PrimitiveType"}, {"annotations", AstDumper::Optional(Annotations())}});
}

void PrimitiveType::Dump(ir::SrcDumper *dumper) const
{
    DumpAnnotations(dumper);

    switch (GetPrimitiveType()) {
        case PrimitiveKind::BYTE:
            dumper->Add("byte");
            break;
        case PrimitiveKind::INT:
            dumper->Add("int");
            break;
        case PrimitiveKind::LONG:
            dumper->Add("long");
            break;
        case PrimitiveKind::SHORT:
            dumper->Add("short");
            break;
        case PrimitiveKind::FLOAT:
            dumper->Add("float");
            break;
        case PrimitiveKind::DOUBLE:
            dumper->Add("double");
            break;
        case PrimitiveKind::BOOLEAN:
            dumper->Add("boolean");
            break;
        case PrimitiveKind::CHAR:
            dumper->Add("char");
            break;
        case PrimitiveKind::VOID:
            dumper->Add("void");
            break;
        default:
            ES2PANDA_UNREACHABLE();
    }
}

checker::Type *PrimitiveType::GetType([[maybe_unused]] checker::Checker *checker)
{
    switch (GetPrimitiveType()) {
        case PrimitiveKind::BYTE: {
            SetTsType(checker->GlobalByteBuiltinType());
            return TsType();
        }
        case PrimitiveKind::SHORT: {
            SetTsType(checker->GlobalShortBuiltinType());
            return TsType();
        }
        case PrimitiveKind::INT: {
            SetTsType(checker->GlobalIntBuiltinType());
            return TsType();
        }
        case PrimitiveKind::LONG: {
            SetTsType(checker->GlobalLongBuiltinType());
            return TsType();
        }
        case PrimitiveKind::FLOAT: {
            SetTsType(checker->GlobalFloatBuiltinType());
            return TsType();
        }
        case PrimitiveKind::DOUBLE: {
            SetTsType(checker->GlobalDoubleBuiltinType());
            return TsType();
        }
        case PrimitiveKind::BOOLEAN: {
            SetTsType(checker->GlobalBooleanBuiltinType());
            return TsType();
        }
        case PrimitiveKind::CHAR: {
            SetTsType(checker->GlobalCharBuiltinType());
            return TsType();
        }
        case PrimitiveKind::VOID: {
            SetTsType(checker->GlobalUndefinedType());
            return TsType();
        }
        default: {
            ES2PANDA_UNREACHABLE();
        }
    }
}

PrimitiveType *PrimitiveType::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<PrimitiveType>(GetPrimitiveType(), allocator);
    ES2PANDA_ASSERT(clone != nullptr);

    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    if (HasAnnotations()) {
        clone->SetAnnotations(Annotations());
    }

    clone->SetRange(Range());
    return clone;
}
}  // namespace ark::es2panda::ir
