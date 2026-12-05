cmake_minimum_required(VERSION 3.21)
project(ArcCore LANGUAGES C CXX OBJCXX)
if(NOT APPLE)
  message(FATAL_ERROR "ArcCore requires macOS")
endif()
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_MODULE_PATH ${CMAKE_MODULE_PATH} "${CEF_ROOT}/cmake")
find_package(CEF REQUIRED)
add_subdirectory(${CEF_LIBCEF_DLL_WRAPPER_PATH} libcef_dll_wrapper)
SET_CEF_TARGET_OUT_DIR()
set(VERSION_SHORT "0.1.0")
set(EXECUTABLE_NAME "ArcCore")
set(PRODUCT_NAME "ArcCore")
set(BUNDLE_ID_SUFFIX "")
configure_file(src/Info.plist.in "${CMAKE_CURRENT_BINARY_DIR}/main-Info.plist" @ONLY)
add_executable(ArcCore MACOSX_BUNDLE src/main.mm src/core.mm src/transport.mm src/original_caller.mm src/site_notice_center.mm)
SET_EXECUTABLE_TARGET_PROPERTIES(ArcCore)
target_compile_options(ArcCore PRIVATE -fobjc-arc -std=c++20)
# Optional trusted BUILD input only. It never changes acceptedVersion0.
set(ARCCORE_PARENT_POLICY_HEADER "" CACHE FILEPATH "Exact precompile parent policy input")
if(ARCCORE_PARENT_POLICY_HEADER)
  if(NOT EXISTS "${ARCCORE_PARENT_POLICY_HEADER}" OR IS_DIRECTORY "${ARCCORE_PARENT_POLICY_HEADER}")
    message(FATAL_ERROR "Missing exact parent policy input")
  endif()
  file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/trusted-parent-policy")
  configure_file("${ARCCORE_PARENT_POLICY_HEADER}" "${CMAKE_CURRENT_BINARY_DIR}/trusted-parent-policy/original_parent_policy.generated.inc" COPYONLY)
  target_include_directories(ArcCore PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/trusted-parent-policy")
  target_compile_definitions(ArcCore PRIVATE ARCCORE_BUILD_HAS_PARENT_POLICY=1)
endif()

target_link_libraries(ArcCore libcef_dll_wrapper ${CEF_STANDARD_LIBS} "-framework Cocoa" "-framework QuartzCore" "-framework Security" "-framework ApplicationServices" -lbsm)
set_target_properties(ArcCore PROPERTIES MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_BINARY_DIR}/main-Info.plist")
set(CEF_APP "${CEF_TARGET_OUT_DIR}/ArcCore.app")
# Unlike the sample's ln -sf, -sfn never follows an existing directory link
# on an incremental relink, which would create Resources/Resources and A/A.
set(CORE_FRAMEWORK "${CEF_APP}/Contents/Frameworks/Chromium Embedded Framework.framework")
add_custom_command(TARGET ArcCore POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E copy_directory "${CEF_BINARY_DIR}/Chromium Embedded Framework.framework" "${CORE_FRAMEWORK}/Versions/A"
  COMMAND ln -sfn "Versions/A/Chromium Embedded Framework" "${CORE_FRAMEWORK}/Chromium Embedded Framework"
  COMMAND ln -sfn "Versions/A/Libraries" "${CORE_FRAMEWORK}/Libraries"
  COMMAND ln -sfn "Versions/A/Resources" "${CORE_FRAMEWORK}/Resources"
  COMMAND ln -sfn "A" "${CORE_FRAMEWORK}/Versions/Current"
  VERBATIM)
foreach(suffix ${CEF_HELPER_APP_SUFFIXES})
  string(REPLACE ":" ";" parts "${suffix}")
  list(GET parts 0 name)
  list(GET parts 1 target)
  list(GET parts 2 BUNDLE_ID_SUFFIX)
  set(BUNDLE_ID_SUFFIX ".helper${BUNDLE_ID_SUFFIX}")
  set(EXECUTABLE_NAME "ArcCore Helper${name}")
  set(PRODUCT_NAME "${EXECUTABLE_NAME}")
  configure_file(src/Info.plist.in "${CMAKE_CURRENT_BINARY_DIR}/helper${target}.plist" @ONLY)
  # Chrome's helpers link libSystem and libsandbox and export nothing; so do
  # these, but for the renderer, whose CefApp (MediaRenderer) needs the C++
  # wrapper, and the Alerts helper, whose notification service hands Arc what
  # it would post (site_notice_center.mm).
  if(target STREQUAL "_renderer")
    add_executable(ArcCore_Helper${target} MACOSX_BUNDLE src/helper.mm)
  elseif(target STREQUAL "_alerts")
    add_executable(ArcCore_Helper${target} MACOSX_BUNDLE src/helper_lean.c src/site_notice_center.mm)
  else()
    add_executable(ArcCore_Helper${target} MACOSX_BUNDLE src/helper_lean.c)
  endif()
  SET_EXECUTABLE_TARGET_PROPERTIES(ArcCore_Helper${target})
  if(target STREQUAL "_renderer")
    target_compile_options(ArcCore_Helper${target} PRIVATE -fobjc-arc -std=c++20)
    target_link_libraries(ArcCore_Helper${target} libcef_dll_wrapper ${CEF_STANDARD_LIBS})
  elseif(target STREQUAL "_alerts")
    target_compile_definitions(ArcCore_Helper${target} PRIVATE ARC_ALERTS_HELPER=1)
    target_compile_options(ArcCore_Helper${target} PRIVATE $<$<COMPILE_LANGUAGE:OBJCXX>:-fobjc-arc -std=c++20>)
    target_link_libraries(ArcCore_Helper${target} "-framework Foundation" "-framework AppKit")
  endif()
  set_target_properties(ArcCore_Helper${target} PROPERTIES OUTPUT_NAME "${EXECUTABLE_NAME}"
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_BINARY_DIR}/helper${target}.plist")
  add_dependencies(ArcCore ArcCore_Helper${target})
  add_custom_command(TARGET ArcCore POST_BUILD COMMAND ${CMAKE_COMMAND} -E copy_directory
    "${CEF_TARGET_OUT_DIR}/${EXECUTABLE_NAME}.app" "${CEF_APP}/Contents/Frameworks/${EXECUTABLE_NAME}.app" VERBATIM)
  list(APPEND HELPER_COPIES COMMAND ${CMAKE_COMMAND} -E copy_directory
    "${CEF_TARGET_OUT_DIR}/${EXECUTABLE_NAME}.app" "${CEF_APP}/Contents/Frameworks/${EXECUTABLE_NAME}.app")
  list(APPEND HELPER_TARGETS ArcCore_Helper${target})
endforeach()
# ArcCore's post-build copies run only when ArcCore itself links. A change to
# the helpers alone (media_renderer.h) rebuilt them in Release and left
# ArcCore.app, and so Arc, with the old ones. The helpers are copied in on
# every build: a few megabytes, and never a stale helper. (A link dependency
# on them can't be named: make reads "Helper (GPU)" as an archive member.)
add_custom_target(ArcCore_HelperCopies ${HELPER_COPIES} VERBATIM)
add_dependencies(ArcCore_HelperCopies ${HELPER_TARGETS})
add_dependencies(ArcCore ArcCore_HelperCopies)
