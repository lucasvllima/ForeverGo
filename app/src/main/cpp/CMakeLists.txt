cmake_minimum_required(VERSION 3.22.1)

Project(Pluvia)

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -O2 -Wno-unused-function -Wimplicit-function-declaration")
set(CMAKE_SHARED_LINKER_FLAGS_RELEASE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE} -s")

# tools/build_renderer.sh: only vulkan_renderer and what it links, sources from tools/fetch_renderer_sources.sh.
option(FG_RENDERER_ONLY "Build only vulkan_renderer and its dependencies" OFF)

#add_subdirectory(proot)
if(NOT FG_RENDERER_ONLY)
add_subdirectory(virglrenderer)
endif()
add_subdirectory(lsfg-vk-android/thirdparty/dxbc EXCLUDE_FROM_ALL)
if(NOT FG_RENDERER_ONLY)
add_subdirectory(patchelf)
endif()
add_subdirectory(extras/adrenotools)

if(NOT FG_RENDERER_ONLY)
add_library(winlator SHARED
            winlator/drawable.c
            winlator/sysvshared_memory.c
            winlator/xconnector_epoll.c
            winlator/alsa_client.c
            winlator/patchelf_wrapper.cpp)

target_link_libraries(winlator
                      log
                      android
                      jnigraphics
                      aaudio
                      EGL
                      GLESv2
                      GLESv3)

target_link_options(winlator PRIVATE -Wl,-z,max-page-size=16384)
endif()

find_program(GLSLANG_VALIDATOR glslangValidator)
if(GLSLANG_VALIDATOR)
foreach(stage vert frag)
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.h
    COMMAND ${GLSLANG_VALIDATOR} -V --vn window_${stage}_code -x
            -o ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.h
            ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window.${stage}
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window.${stage}
)
endforeach()
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.h
    COMMAND ${GLSLANG_VALIDATOR} -V --vn window_passthrough_frag_code -x
            -o ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.h
            ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window_passthrough.frag
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window_passthrough.frag
)
else()
# The NDK ships glslc, not glslangValidator. Its C output is only the word list, so a fixed header wraps it.
file(GLOB GLSLC_DIRS ${ANDROID_NDK}/shader-tools/*)
find_program(GLSLC glslc HINTS ${GLSLC_DIRS} REQUIRED)
foreach(stage vert frag)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.h
     "#pragma once\nconst uint32_t window_${stage}_code[] =\n#include \"window_${stage}.inc\"\n;\n")
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.inc
    COMMAND ${GLSLC} -mfmt=c -o ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.inc
            ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window.${stage}
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window.${stage}
)
list(APPEND WINDOW_SHADER_INCS ${CMAKE_CURRENT_BINARY_DIR}/window_${stage}.inc)
endforeach()
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.h
     "#pragma once\nconst uint32_t window_passthrough_frag_code[] =\n#include \"window_passthrough_frag.inc\"\n;\n")
add_custom_command(
    OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.inc
    COMMAND ${GLSLC} -mfmt=c -o ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.inc
            ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window_passthrough.frag
    DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/winlator/window_passthrough.frag
)
list(APPEND WINDOW_SHADER_INCS ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.inc)
endif()

# WFG's shaders, each as the <name>_comp array and <name>_comp_size its source includes.
file(GLOB GLSLC_DIRS ${ANDROID_NDK}/shader-tools/*)
find_program(GLSLC glslc HINTS ${GLSLC_DIRS} REQUIRED)
file(GLOB WFG_SHADERS CONFIGURE_DEPENDS ${CMAKE_CURRENT_SOURCE_DIR}/wfg/include/shaders/*.comp)
foreach(shader ${WFG_SHADERS})
get_filename_component(name ${shader} NAME_WE)
set(inc ${CMAKE_CURRENT_BINARY_DIR}/shaders/${name}_comp.inc)
file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/shaders/${name}_comp.spv.h
     "static const uint32_t ${name}_comp[] =\n#include \"${name}_comp.inc\"\n;\nstatic const size_t ${name}_comp_size = sizeof(${name}_comp);\n")
add_custom_command(OUTPUT ${inc} COMMAND ${GLSLC} --target-env=vulkan1.1 -O -mfmt=c -o ${inc} ${shader} DEPENDS ${shader})
list(APPEND WFG_SHADER_INCS ${inc})
endforeach()

add_library(vulkan_renderer SHARED
            winlator/vulkan_jni.cpp
            winlator/VulkanRendererContext.cpp
            winlator/VulkanRendererScanout.cpp
            winlator/VulkanRendererLsfg.cpp
            winlator/VulkanRendererSpacing.cpp
            lsfg/vk_dispatch.c
            lsfg/lsfg_dll.c
            lsfg/lsfg_dxbc.cpp
            lsfg/lsfg_probe.c
            lsfg/lsfg_jni.c
            lsfg/lsfg_common.cpp
            lsfg/lsfg_shaders.cpp
            lsfg/lsfg_mipmaps.cpp
            lsfg/lsfg_generate.cpp
            lsfg/lsfg_alpha.cpp
            lsfg/lsfg_beta.cpp
            lsfg/lsfg_gamma.cpp
            lsfg/lsfg_delta.cpp
            lsfg/lsfg_chain.cpp
            lsfg/lsfg_pacer.cpp
            lsfg/vkr_lsfg.cpp
            framegen/framegen_support.c
            framegen/framegen_report.cpp
            framegen/framegen_lsfg.cpp
            framegen/framegen_zerofg.cpp
            framegen/framegen_wfg.cpp
            wfg/src/vkr_dis.c
            zerofg/src/zerofg.cc
            zerofg/src/df/df_context.cc
            zerofg/src/hud/hud_layer.cc
            ${WFG_SHADER_INCS}
            ${CMAKE_CURRENT_BINARY_DIR}/window_vert.h
            ${CMAKE_CURRENT_BINARY_DIR}/window_frag.h
            ${CMAKE_CURRENT_BINARY_DIR}/window_passthrough_frag.h
            ${WINDOW_SHADER_INCS})
set_source_files_properties(zerofg/src/zerofg.cc zerofg/src/df/df_context.cc zerofg/src/hud/hud_layer.cc
                            framegen/framegen_zerofg.cpp
                            PROPERTIES COMPILE_FLAGS "-std=c++20 -Wno-missing-field-initializers")

target_include_directories(vulkan_renderer PRIVATE
                           ${CMAKE_CURRENT_BINARY_DIR}
                           ${CMAKE_CURRENT_SOURCE_DIR}/winlator
                           ${CMAKE_CURRENT_SOURCE_DIR}/lsfg
                           ${CMAKE_CURRENT_SOURCE_DIR}/wfg/include
                           ${CMAKE_CURRENT_SOURCE_DIR}/zerofg/include
                           ${CMAKE_CURRENT_SOURCE_DIR}/zerofg/src
                           ${CMAKE_CURRENT_SOURCE_DIR}/zerofg/shaders/prebuilt/rc3)

set_target_properties(vulkan_renderer PROPERTIES
                      CXX_STANDARD 17
                      CXX_STANDARD_REQUIRED ON)

target_compile_options(vulkan_renderer PRIVATE
                       -Wall -Wextra -fvisibility=hidden)

target_link_libraries(vulkan_renderer
                      log
                      android
                      vulkan
                      adrenotools
                      dxbc
                      dl
                      atomic)

target_link_options(vulkan_renderer PRIVATE -Wl,-z,max-page-size=16384)
