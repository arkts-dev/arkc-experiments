/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

 /*---
  file_name: ani_test_class_ops_class_find_field
---*/

class Point {
    x: int;
    y: int;
    getRadius: (p: Point) => double = (p: Point) => Math.sqrt(p.x * p.x + p.y * p.y);
}

class ExtendedPoint extends Point {
    public z: int;
}

class Vector {
    private p1: Point | ExtendedPoint | null = null;
    private p2: Point | ExtendedPoint | null = null;
    readonly length: number;
}

interface IFigure {
    points: ExtendedPoint[];
    vectors: Vector[];
}

class Circle implements IFigure {
    points: ExtendedPoint[] = [];
    vectors: Vector[] = [];
    protected radius: Vector = new Vector();
    protected center: Point | ExtendedPoint = new Point();
}

class Sphere extends Circle {}

class Space {
    objects: [Circle, Sphere, Vector, ExtendedPoint, Point];
    private dimension: int;
    name: string;
    constructor(objects: [Circle, Sphere, Vector, ExtendedPoint, Point], name: string) {
        this.objects = objects;
        this.name = name;
    }
}

interface FigureOptions {
    points?: ExtendedPoint[];
    vectors?: Vector[];
}

class UniversalFigureHandler {
    figure: FigureOptions;
    constructor(figure: FigureOptions) {
        this.figure = figure;
    }
}

class NamedSpaceHandler {
    space: Space;
    constructor(space: Space) {
        this.space = space;
    }
}

class Parent {
    parentField: int;
    overridedField: int;
}
class Child extends Parent {
    childField: int;
    overridedField: int = 0;
}