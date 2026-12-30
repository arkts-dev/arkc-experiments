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
#include "ir/astNodeHelpers.h"
#include "ir/base/classProperty.h"
#include "ir/base/property.h"
#include "ir/base/spreadElement.h"
#include "ir/ets/parameterExpression.h"
#include "ir/ets/typeReference.h"
#include "ir/expression.h"
#include "ir/expressions/assignmentExpression.h"
#include "ir/expressions/identifier.h"
#include "ir/expressions/memberExpression.h"
#include "ir/expressions/updateExpression.h"
#include "ir/module/exportSpecifier.h"
#include "ir/module/importSpecifier.h"
#include "ir/srcDump.h"
#include "ir/statements/forOfStatement.h"
#include "ir/statements/variableDeclarator.h"
#include "ir/ts/tsEnumMember.h"
#include "ir/typeNode.h"
#include "varbinder/binder.h"

namespace ark::es2panda::ir {

AstNode const *BindingWrite(Identifier const *identifier) noexcept
{
    AstNode const *child = identifier;
    for (auto *parent = child->Parent(); parent != nullptr; child = parent, parent = parent->Parent()) {
        if (parent->IsAssignmentExpression()) {
            return parent->AsAssignmentExpression()->Left() == child ? parent : nullptr;
        }
        if (parent->IsUpdateExpression()) {
            return parent->AsUpdateExpression()->Argument() == child ? parent : nullptr;
        }
        if (parent->IsForOfStatement()) {
            return parent->AsForOfStatement()->Left() == child ? parent : nullptr;
        }
        if (parent->IsAssignmentPattern()) {
            if (parent->AsAssignmentPattern()->Left() != child) {
                return nullptr;
            }
        } else if (parent->IsRestElement()) {
            if (parent->AsRestElement()->Argument() != child) {
                return nullptr;
            }
        } else if (!parent->IsDestructuring() && !parent->IsArrayPattern() && !parent->IsTSNonNullExpression()) {
            return nullptr;
        }
    }
    return nullptr;
}

IdentifierRole Identifier::Role() const noexcept
{
    auto *child = static_cast<AstNode const *>(this);
    for (auto *parent = Parent(); parent != nullptr; child = parent, parent = parent->Parent()) {
        switch (parent->Type()) {
            case AstNodeType::BREAK_STATEMENT:
            case AstNodeType::CONTINUE_STATEMENT:
            case AstNodeType::LABELLED_STATEMENT:
                return IdentifierRole::LABEL;
            case AstNodeType::ANNOTATION_USAGE:
                return IdentifierRole::ANNOTATION_NAME;
            case AstNodeType::TYPE_REFERENCE:
                if (parent->Parent() != nullptr && parent->Parent()->IsAnnotationUsage() &&
                    parent->AsTypeReference()->TargetName() == this) {
                    return IdentifierRole::ANNOTATION_NAME;
                }
                return IdentifierRole::TYPE_NAME;
            case AstNodeType::IMPORT_DEFAULT_SPECIFIER:
            case AstNodeType::IMPORT_NAMESPACE_SPECIFIER:
                return IdentifierRole::IMPORT_EXPORT;
            case AstNodeType::IMPORT_SPECIFIER:
                return parent->AsImportSpecifier()->Imported() == child ? IdentifierRole::IMPORT_EXPORT
                                                                       : IdentifierRole::BINDING;
            case AstNodeType::EXPORT_SPECIFIER: {
                auto *spec = parent->AsExportSpecifier();
                if (spec->DefaultValue() == child) {
                    return IdentifierRole::VALUE;
                }
                return spec->Local() == child ? IdentifierRole::IMPORT_EXPORT : IdentifierRole::BINDING;
            }
            case AstNodeType::MEMBER_EXPRESSION: {
                auto *member = parent->AsMemberExpression();
                return member->Property() == child && !member->IsComputed() ? IdentifierRole::SELECTOR
                                                                            : IdentifierRole::VALUE;
            }
            case AstNodeType::PROPERTY: {
                auto *property = parent->AsProperty();
                if (property->Value() != child) {
                    return property->IsComputed() ? IdentifierRole::VALUE : IdentifierRole::SELECTOR;
                }
                continue;
            }
            case AstNodeType::CLASS_PROPERTY:
                return parent->AsClassProperty()->Value() == child ? IdentifierRole::VALUE : IdentifierRole::BINDING;
            case AstNodeType::TS_ENUM_MEMBER:
                return parent->AsTSEnumMember()->Init() == child ? IdentifierRole::VALUE : IdentifierRole::BINDING;
            case AstNodeType::VARIABLE_DECLARATOR:
                return parent->AsVariableDeclarator()->Init() == child ? IdentifierRole::VALUE : IdentifierRole::BINDING;
            case AstNodeType::PARAMETER_EXPRESSION:
                return parent->AsParameterExpression()->Initializer() == child ? IdentifierRole::VALUE
                                                                               : IdentifierRole::BINDING;
            case AstNodeType::CATCH_CLAUSE:
            case AstNodeType::METHOD_DEFINITION:
            case AstNodeType::SCRIPT_FUNCTION:
            case AstNodeType::CLASS_DEFINITION:
            case AstNodeType::ANNOTATION_DECLARATION:
            case AstNodeType::STRUCT_DECLARATION:
            case AstNodeType::TS_ENUM_DECLARATION:
            case AstNodeType::TS_INTERFACE_DECLARATION:
            case AstNodeType::TS_MODULE_DECLARATION:
            case AstNodeType::TS_TYPE_ALIAS_DECLARATION:
            case AstNodeType::TS_TYPE_PARAMETER:
                return IdentifierRole::BINDING;
            case AstNodeType::ASSIGNMENT_PATTERN:
                if (parent->AsAssignmentPattern()->Left() != child) {
                    return IdentifierRole::VALUE;
                }
                [[fallthrough]];
            case AstNodeType::DESTRUCTURING:
            case AstNodeType::ARRAY_PATTERN:
            case AstNodeType::OBJECT_PATTERN:
            case AstNodeType::REST_ELEMENT:
                // The enclosing declaration or assignment owns the pattern.
                continue;
            default:
                return IdentifierRole::VALUE;
        }
    }
    return IdentifierRole::VALUE;
}

bool Identifier::IsReceiver() const noexcept
{
    return Name() == varbinder::Binder::MANDATORY_PARAM_THIS;
}

Identifier::Identifier([[maybe_unused]] Tag const tag, Identifier const &other, ArenaAllocator *const allocator)
    : AnnotatedExpression(static_cast<AnnotatedExpression const &>(other), allocator),
      accessors_(other.accessors_),
      name_(other.name_)
{
}

Identifier::Identifier(ArenaAllocator *const allocator) : Identifier(ERROR_LITERAL, allocator) {}

Identifier::Identifier(util::StringView name, [[maybe_unused]] ArenaAllocator *allocator, Lookup lookup)
    : AnnotatedExpression(AstNodeType::IDENTIFIER), name_(name)
{
    LookupField::Set(static_cast<uint64_t>(lookup), &bitFields_);
}

Identifier::Identifier(util::StringView const name, TypeNode *const typeAnnotation,
                       [[maybe_unused]] ArenaAllocator *const allocator)
    : AnnotatedExpression(AstNodeType::IDENTIFIER, typeAnnotation), name_(name)
{
}

Identifier *Identifier::Clone(ArenaAllocator *const allocator, AstNode *const parent)
{
    auto *const clone = allocator->New<Identifier>(Tag {}, *this, allocator);
    ES2PANDA_ASSERT(clone != nullptr);

    clone->SetTsType(TsType());
    if (parent != nullptr) {
        clone->SetParent(parent);
    }

    clone->SetRange(Range());
    return clone;
}

void Identifier::TransformChildren(const NodeTransformer &cb)
{
    if (auto *typeAnnotation = TypeAnnotation(); typeAnnotation != nullptr) {
        if (auto *transformedNode = cb(typeAnnotation); typeAnnotation != transformedNode) {
            typeAnnotation->SetTransformedNode(transformedNode);
            SetTsTypeAnnotation(static_cast<TypeNode *>(transformedNode));
        }
    }
}

void Identifier::Iterate(const NodeTraverser &cb) const
{
    if (TypeAnnotation() != nullptr) {
        cb(TypeAnnotation());
    }
}

void Identifier::Dump(ir::AstDumper *dumper) const
{
    if (IsErrorPlaceHolder()) {
        dumper->Add({{"type", "ErrorIdentifier"}, {"typeAnnotation", AstDumper::Optional(TypeAnnotation())}});
        return;
    }
    dumper->Add({{"type", "Identifier"}, {"name", Name()}, {"typeAnnotation", AstDumper::Optional(TypeAnnotation())}});
}

void Identifier::Dump(ir::SrcDumper *dumper) const
{
    if (IsErrorPlaceHolder()) {
        dumper->Add("/* missing identifier */");
        return;
    }
    if (IsReceiver()) {
        dumper->Add("this");
        return;
    }

    dumper->Add(Name().Utf8());
    if (dumper->IsDeclgen()) {
        dumper->GetDeclgen()->Reference(dumper, this);
    }
}

std::string Identifier::ToString() const
{
    if (!Name().Empty() && !Name().Is(ERROR_LITERAL)) {
        return std::string {Name().Utf8()};
    }

    return AnnotatedExpression::ToString();
}
}  // namespace ark::es2panda::ir
