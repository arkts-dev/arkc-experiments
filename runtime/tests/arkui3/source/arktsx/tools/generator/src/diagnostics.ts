/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { DiagnosticMessageGroup, forEachChild, Location } from '@idlizer/core';
import {
  hasExtAttribute,
  IDLBooleanType,
  IDLBufferType,
  IDLExtendedAttributes,
  IDLF32Type,
  IDLF64Type,
  IDLFile,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLI8Type,
  IDLNode,
  IDLNumberType,
  IDLObjectType,
  IDLPointerType,
  IDLPrimitiveType,
  IDLReferenceType,
  IDLStringType,
  IDLThisType,
  IDLType,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLU8Type,
  IDLVoidType,
  IDLContainerUtils,
  isContainerType,
  isEnum,
  isInterface,
  isMethod,
  isNamedNode,
  isOptionalType,
  isParameter,
  isPrimitiveType,
  isProperty,
  isReferenceType,
  isType,
  isUnionType,
  printType,
} from '@idlizer/core/idl';
import { GeneratorLibrary } from './library';
import { OUT_TYPE_NAME } from './shared';

const InputFatal = new DiagnosticMessageGroup('error', 'InputFatal', 'Input error');
const InputWarning = new DiagnosticMessageGroup('warning', 'InputWarning', 'Input warning');

function over<T, U>(x: T | undefined, op: (x: T) => U): U | undefined {
  if (x === undefined) {
    return undefined;
  }
  return op(x);
}

class DiagnosticRunner {
  constructor(private library: GeneratorLibrary) {}

  private specialTypes = new Set<string>([OUT_TYPE_NAME]);

  private readonly dataClassPrimitiveTypes = new Set<IDLPrimitiveType>([
    IDLBooleanType,
    IDLI8Type,
    IDLU8Type,
    IDLI16Type,
    IDLU16Type,
    IDLI32Type,
    IDLU32Type,
    IDLI64Type,
    IDLU64Type,
    IDLF32Type,
    IDLF64Type,
    IDLPointerType,
    IDLVoidType,
  ]);

  private readonly peerClassPrimitiveTypes = new Set<IDLPrimitiveType>([
    IDLBooleanType,
    IDLI8Type,
    IDLU8Type,
    IDLI16Type,
    IDLU16Type,
    IDLI32Type,
    IDLU32Type,
    IDLI64Type,
    IDLU64Type,
    IDLF32Type,
    IDLF64Type,
    IDLPointerType,
    IDLVoidType,
    IDLStringType,
    IDLBufferType,
    IDLThisType,
    IDLObjectType,
  ]);

  private forEach(op: (node: IDLNode) => void | (() => void)) {
    this.library.files.forEach((file) => {
      this.withFile(file, () => {
        forEachChild(file, (node) => op(node));
      });
    });
  }

  private currentFile: IDLFile | undefined = undefined;
  private withFile<T>(file: IDLFile, op: () => T): T {
    this.currentFile = file;
    const r = op();
    this.currentFile = undefined;
    return r;
  }

  private fileLocation(): Location[] {
    return over(this.currentFile?.fileName, (documentPath) => [{ documentPath }]) ?? [];
  }

  private nodeLocation(node: IDLNode): Location[] {
    return over(node.nodeLocation, (x) => [x]) ?? this.fileLocation();
  }

  private nameLocation(node: IDLNode): Location[] {
    return over(node.nameLocation, (x) => [x]) ?? this.fileLocation();
  }

  private alreadyCheckedReferences: Set<IDLReferenceType> = new Set();
  checkLegacyTypes() {
    this.forEach((node) => {
      if (isReferenceType(node) && node.name === 'KFloat32ArrayPtr') {
        this.alreadyCheckedReferences.add(node);
        InputFatal.reportDiagnosticMessage(
          this.nodeLocation(node),
          'Outdated type. Use buffer instead',
          'This type was inherited from .d.ts, but should be replaced with buffer'
        );
      }
      if (isReferenceType(node) && node.name === 'KInt32ArrayPtr') {
        this.alreadyCheckedReferences.add(node);
        InputFatal.reportDiagnosticMessage(
          this.nodeLocation(node),
          'Outdated type. Use buffer instead',
          'This type was inherited from .d.ts, but should be replaced with buffer'
        );
      }
    });
  }

  private checkDataClassTypes(type: IDLType): boolean {
    type = this.library.followTypedefs(type);
    if (type === IDLNumberType) return false;
    if (isPrimitiveType(type)) return this.dataClassPrimitiveTypes.has(type);
    if (isOptionalType(type)) return false;
    if (isContainerType(type)) return false;
    if (isUnionType(type)) return false;
    if (isReferenceType(type)) {
      const decl = this.library.toDeclarationSafe(type);
      if (decl && (isEnum(decl) || isInterface(decl))) return true;
      return false;
    }
    return false;
  }

  private checkPeerClassTypes(type: IDLType): boolean {
    type = this.library.followTypedefs(type);
    if (type === IDLNumberType) return false;
    if (isPrimitiveType(type)) return this.peerClassPrimitiveTypes.has(type);
    if (isOptionalType(type)) return this.checkPeerClassTypes(type.type);
    if (isContainerType(type)) {
      if (!IDLContainerUtils.isSequence(type)) return false;
      return type.elementType.every((t: IDLType) => this.checkPeerClassTypes(t));
    }
    if (isReferenceType(type)) {
      if (this.alreadyCheckedReferences.has(type)) return true;
      if (this.specialTypes.has(type.name)) return true;
      const decl = this.library.toDeclarationSafe(type);
      if (decl && (isEnum(decl) || isInterface(decl))) return true;
      return false;
    }
    if (isUnionType(type)) return type.types.every((t: IDLType) => this.checkPeerClassTypes(t));
    return false;
  }

  private findNearestLocation(node: IDLNode, ancestors: IDLNode[]): { location: Location[]; context: string } {
    if (node.nodeLocation) return { location: this.nodeLocation(node), context: '' };
    for (let i = ancestors.length - 1; i >= 0; i--) {
      const ancestor = ancestors[i];
      if (ancestor.nodeLocation) {
        const path = ancestors
          .slice(i)
          .map((n) => this.describeNode(n))
          .concat(this.describeNode(node));
        return { location: this.nodeLocation(ancestor), context: path.join(' → ') };
      }
    }
    return { location: this.fileLocation(), context: '' };
  }

  private describeNode(node: IDLNode): string {
    if (isInterface(node)) return `interface ${node.name}`;
    if (isMethod(node)) return `method ${node.name}`;
    if (isProperty(node)) return `property ${node.name}`;
    if (isParameter(node)) return `parameter ${node.name}`;
    if (isNamedNode(node)) return node.name;
    return printType(node as IDLType);
  }

  checkSupportedTypes() {
    const context: ('peer-class' | 'data-class')[] = ['peer-class'];
    const ancestors: IDLNode[] = [];
    this.library.files.forEach((file) => {
      this.withFile(file, () => {
        forEachChild(
          file,
          (node) => {
            ancestors.push(node);
            if (isInterface(node)) {
              if (node.extendedAttributes?.find((x) => x.name === 'DataClass')) {
                context.push('data-class');
              } else {
                context.push('peer-class');
              }
            }
            if (isType(node)) {
              const top = context.at(-1);
              let result = true;
              if (top === 'data-class') {
                result = this.checkDataClassTypes(node);
              } else {
                result = this.checkPeerClassTypes(node);
              }
              if (!result) {
                const { location, context: nodeContext } = this.findNearestLocation(node, ancestors);
                const detail = nodeContext
                  ? `Not supported type "${printType(node)}" in "${top}" context, at ${nodeContext}`
                  : `Not supported type "${printType(node)}" in "${top}" context`;
                InputFatal.reportDiagnosticMessage(location, detail, detail);
              }
            }
          },
          () => {
            const node = ancestors.pop();
            if (node && isInterface(node)) {
              context.pop();
            }
          }
        );
      });
    });
  }

  checkMethods() {
    this.forEach((node) => {
      if (isMethod(node) && node.name === 'getFinalizer') {
        InputFatal.reportDiagnosticMessage(
          this.nodeLocation(node),
          'This method is collides with generated',
          'Do not provide explicit getFinalizer method. It would be generated'
        );
      }
    });
  }

  checkUnresolvedReferences() {
    this.forEach((node) => {
      if (isReferenceType(node)) {
        if (this.alreadyCheckedReferences.has(node)) {
          return;
        }
        const found = this.library.toDeclarationSafe(node);
        if (!found && !this.specialTypes.has(node.name)) {
          InputFatal.reportDiagnosticMessage(
            this.nodeLocation(node),
            'Unresolved reference',
            'The reference is not resolved'
          );
        }
      }
    });
  }

  checkDataClasses() {
    this.forEach((node) => {
      if (isInterface(node) && hasExtAttribute(node, IDLExtendedAttributes.DataClass)) {
        if (node.methods.length) {
          InputWarning.reportDiagnosticMessage(
            this.nameLocation(node),
            'DataClass has methods',
            'DataClass methods will be ignored'
          );
        }
      }
    });
  }

  checkOutReferences() {
    this.forEach((node) => {
      if (isReferenceType(node) && node.name === OUT_TYPE_NAME) {
        if (!node.typeArguments || node.typeArguments.length !== 1) {
          InputFatal.reportDiagnosticMessage(
            this.nameLocation(node),
            'Out parameter must has exactly one type argument',
            'Out parameter must has exactly one type argument'
          );
          return;
        }
        const supportedOutParameters = new Set<IDLType>([
          IDLI8Type,
          IDLU8Type,
          IDLI16Type,
          IDLU16Type,
          IDLI32Type,
          IDLU32Type,
          IDLI64Type,
          IDLU64Type,
          IDLF32Type,
          IDLF64Type,
        ]);
        if (!supportedOutParameters.has(node.typeArguments[0])) {
          InputFatal.reportDiagnosticMessage(
            this.nameLocation(node.typeArguments[0]),
            'Not supported out parameter',
            'Not supported out parameter. Only integer types, f32 and f64 types are supported'
          );
          return;
        }
        if (node.parent && isParameter(node.parent) && node.parent.parent && !isMethod(node.parent.parent)) {
          InputFatal.reportDiagnosticMessage(
            this.nameLocation(node),
            'Out can be used only as method parameter',
            'Out can be used only as method parameter'
          );
          return;
        }
        if (node.parent && isMethod(node.parent) && node.parent.returnType === node) {
          InputFatal.reportDiagnosticMessage(
            this.nameLocation(node),
            'Out can not be used as return type',
            'Out can not be used as return type'
          );
          return;
        }
      }
    });
  }
}

export function doInputDiagnostics(library: GeneratorLibrary): void {
  const runner = new DiagnosticRunner(library);
  runner.checkLegacyTypes();
  runner.checkSupportedTypes();
  runner.checkMethods();
  runner.checkUnresolvedReferences();
  runner.checkDataClasses();
  runner.checkOutReferences();
}
