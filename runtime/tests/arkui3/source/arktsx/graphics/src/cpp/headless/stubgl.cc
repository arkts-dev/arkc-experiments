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

// No-op EGL/GLES stubs compiled into the HEADLESS graphics module only.
//
// The arm64 Skia prebuilt (subprojects/skia/prebuilt/.../Release-linux-arm64)
// is GL-capable, so even a -Dheadless_only=true build references ~100 EGL/GLES
// symbols. The software-raster headless path never calls GL, so these stubs
// satisfy the linker. If one IS erroneously reached, abort() with a clear
// message -- not a silent return that could cause subtle corruption.
//
// Regenerate from: readelf -W --dyn-syms libGraphicsNativeModule.so \
//   | grep ' UND ' | awk '{print $NF}' | grep -iE '^(egl|gl)'
//
// Note: the x64 Skia prebuilt additionally references glXGetCurrentContext and
// glXGetProcAddress. Those are NOT stubbed here — an aborting stub would be
// reached by the "makeGL requires GPU" tests, which expect a catchable "no GL
// context" failure. The MakeGL entry points are compiled out under
// ARKUI3_HEADLESS_ONLY instead (skia/DirectContext.cc, skia/BackendRenderTarget.cc).

#include <cstdio>
#include <cstdlib>

#ifndef ARKUI3_HEADLESS_ONLY
#error "stubgl.cc: ARKUI3_HEADLESS_ONLY not set — this file should only be compiled into headless builds"
#endif

#define GL_STUB() \
    do { \
        fprintf(stderr, "FATAL: GL/EGL called on headless path: %s. Aborting.\n", __func__); \
        fflush(stderr); \
        abort(); \
    } while (0)

extern "C" {
long eglGetCurrentDisplay(void) { GL_STUB(); return 0; }
long eglGetProcAddress(void) { GL_STUB(); return 0; }
long eglQueryString(void) { GL_STUB(); return 0; }
long glActiveTexture(void) { GL_STUB(); return 0; }
long glAttachShader(void) { GL_STUB(); return 0; }
long glBindAttribLocation(void) { GL_STUB(); return 0; }
long glBindBuffer(void) { GL_STUB(); return 0; }
long glBindFramebuffer(void) { GL_STUB(); return 0; }
long glBindRenderbuffer(void) { GL_STUB(); return 0; }
long glBindTexture(void) { GL_STUB(); return 0; }
long glBlendColor(void) { GL_STUB(); return 0; }
long glBlendEquation(void) { GL_STUB(); return 0; }
long glBlendFunc(void) { GL_STUB(); return 0; }
long glBufferData(void) { GL_STUB(); return 0; }
long glBufferSubData(void) { GL_STUB(); return 0; }
long glCheckFramebufferStatus(void) { GL_STUB(); return 0; }
long glClear(void) { GL_STUB(); return 0; }
long glClearColor(void) { GL_STUB(); return 0; }
long glClearStencil(void) { GL_STUB(); return 0; }
long glColorMask(void) { GL_STUB(); return 0; }
long glCompileShader(void) { GL_STUB(); return 0; }
long glCompressedTexImage2D(void) { GL_STUB(); return 0; }
long glCompressedTexSubImage2D(void) { GL_STUB(); return 0; }
long glCopyTexSubImage2D(void) { GL_STUB(); return 0; }
long glCreateProgram(void) { GL_STUB(); return 0; }
long glCreateShader(void) { GL_STUB(); return 0; }
long glCullFace(void) { GL_STUB(); return 0; }
long glDeleteBuffers(void) { GL_STUB(); return 0; }
long glDeleteFramebuffers(void) { GL_STUB(); return 0; }
long glDeleteProgram(void) { GL_STUB(); return 0; }
long glDeleteRenderbuffers(void) { GL_STUB(); return 0; }
long glDeleteShader(void) { GL_STUB(); return 0; }
long glDeleteTextures(void) { GL_STUB(); return 0; }
long glDepthMask(void) { GL_STUB(); return 0; }
long glDisable(void) { GL_STUB(); return 0; }
long glDisableVertexAttribArray(void) { GL_STUB(); return 0; }
long glDrawArrays(void) { GL_STUB(); return 0; }
long glDrawElements(void) { GL_STUB(); return 0; }
long glEnable(void) { GL_STUB(); return 0; }
long glEnableVertexAttribArray(void) { GL_STUB(); return 0; }
long glFinish(void) { GL_STUB(); return 0; }
long glFlush(void) { GL_STUB(); return 0; }
long glFramebufferRenderbuffer(void) { GL_STUB(); return 0; }
long glFramebufferTexture2D(void) { GL_STUB(); return 0; }
long glFrontFace(void) { GL_STUB(); return 0; }
long glGenBuffers(void) { GL_STUB(); return 0; }
long glGenerateMipmap(void) { GL_STUB(); return 0; }
long glGenFramebuffers(void) { GL_STUB(); return 0; }
long glGenRenderbuffers(void) { GL_STUB(); return 0; }
long glGenTextures(void) { GL_STUB(); return 0; }
long glGetBufferParameteriv(void) { GL_STUB(); return 0; }
long glGetError(void) { GL_STUB(); return 0; }
long glGetFramebufferAttachmentParameteriv(void) { GL_STUB(); return 0; }
long glGetIntegerv(void) { GL_STUB(); return 0; }
long glGetProgramInfoLog(void) { GL_STUB(); return 0; }
long glGetProgramiv(void) { GL_STUB(); return 0; }
long glGetRenderbufferParameteriv(void) { GL_STUB(); return 0; }
long glGetShaderInfoLog(void) { GL_STUB(); return 0; }
long glGetShaderiv(void) { GL_STUB(); return 0; }
long glGetShaderPrecisionFormat(void) { GL_STUB(); return 0; }
long glGetString(void) { GL_STUB(); return 0; }
long glGetUniformLocation(void) { GL_STUB(); return 0; }
long glIsTexture(void) { GL_STUB(); return 0; }
long glLineWidth(void) { GL_STUB(); return 0; }
long glLinkProgram(void) { GL_STUB(); return 0; }
long glPixelStorei(void) { GL_STUB(); return 0; }
long glReadPixels(void) { GL_STUB(); return 0; }
long glRenderbufferStorage(void) { GL_STUB(); return 0; }
long glScissor(void) { GL_STUB(); return 0; }
long glShaderSource(void) { GL_STUB(); return 0; }
long glStencilFunc(void) { GL_STUB(); return 0; }
long glStencilFuncSeparate(void) { GL_STUB(); return 0; }
long glStencilMask(void) { GL_STUB(); return 0; }
long glStencilMaskSeparate(void) { GL_STUB(); return 0; }
long glStencilOp(void) { GL_STUB(); return 0; }
long glStencilOpSeparate(void) { GL_STUB(); return 0; }
long glTexImage2D(void) { GL_STUB(); return 0; }
long glTexParameterf(void) { GL_STUB(); return 0; }
long glTexParameterfv(void) { GL_STUB(); return 0; }
long glTexParameteri(void) { GL_STUB(); return 0; }
long glTexParameteriv(void) { GL_STUB(); return 0; }
long glTexSubImage2D(void) { GL_STUB(); return 0; }
long glUniform1f(void) { GL_STUB(); return 0; }
long glUniform1fv(void) { GL_STUB(); return 0; }
long glUniform1i(void) { GL_STUB(); return 0; }
long glUniform1iv(void) { GL_STUB(); return 0; }
long glUniform2f(void) { GL_STUB(); return 0; }
long glUniform2fv(void) { GL_STUB(); return 0; }
long glUniform2i(void) { GL_STUB(); return 0; }
long glUniform2iv(void) { GL_STUB(); return 0; }
long glUniform3f(void) { GL_STUB(); return 0; }
long glUniform3fv(void) { GL_STUB(); return 0; }
long glUniform3i(void) { GL_STUB(); return 0; }
long glUniform3iv(void) { GL_STUB(); return 0; }
long glUniform4f(void) { GL_STUB(); return 0; }
long glUniform4fv(void) { GL_STUB(); return 0; }
long glUniform4i(void) { GL_STUB(); return 0; }
long glUniform4iv(void) { GL_STUB(); return 0; }
long glUniformMatrix2fv(void) { GL_STUB(); return 0; }
long glUniformMatrix3fv(void) { GL_STUB(); return 0; }
long glUniformMatrix4fv(void) { GL_STUB(); return 0; }
long glUseProgram(void) { GL_STUB(); return 0; }
long glVertexAttrib1f(void) { GL_STUB(); return 0; }
long glVertexAttrib2fv(void) { GL_STUB(); return 0; }
long glVertexAttrib3fv(void) { GL_STUB(); return 0; }
long glVertexAttrib4fv(void) { GL_STUB(); return 0; }
long glVertexAttribPointer(void) { GL_STUB(); return 0; }
long glViewport(void) { GL_STUB(); return 0; }
}
