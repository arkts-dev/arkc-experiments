/*
 * Copyright (c) 2023-2025 Huawei Device Co., Ltd.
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
 let x:()=>long = ()=>64 as long
 x = true ? ():long=>32:x
 x = true ? x:():long=>32
 let y:()=>int = ()=>16 as int
 y = true ? y:():int=>32
 y = true ? ():int=>32:y

/* @@? 16:25 Warning Warning W0026: Unreachable statement. */
/* @@? 17:15 Warning Warning W0026: Unreachable statement. */
/* @@? 19:15 Warning Warning W0026: Unreachable statement. */
/* @@? 20:24 Warning Warning W0026: Unreachable statement. */
