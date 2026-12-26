cmake_minimum_required(VERSION 3.20)
if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
  project(TeeWeaveTiles LANGUAGES CXX)
  # 单独编译的地图 DLL 与客户端内构建的样例同样静态链接 MSVC 运行库。
  set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")
  add_compile_options(/utf-8)
  set(TW_SDK_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../include" CACHE PATH "TeeWeave SDK include directory")
  if(NOT WIN32 OR NOT CMAKE_SIZEOF_VOID_P EQUAL 8 OR NOT EXISTS "${TW_SDK_DIR}/teeweave/sdk.h")
    message(FATAL_ERROR "Use Windows x64 and set TW_SDK_DIR to the SDK include directory")
  endif()
  add_library(tw_sdk INTERFACE)
  target_include_directories(tw_sdk INTERFACE "${TW_SDK_DIR}")
endif()

add_library(tw_map_example SHARED tiles.cpp)
target_link_libraries(tw_map_example PRIVATE tw_sdk)
target_compile_features(tw_map_example PRIVATE cxx_std_17)
target_compile_definitions(tw_map_example PRIVATE TW_PLUGIN_BUILD)
set_target_properties(tw_map_example PROPERTIES PREFIX "")
set_property(TARGET tw_map_example APPEND PROPERTY LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/manifest.ini")
add_custom_command(TARGET tw_map_example POST_BUILD
  COMMAND ${CMAKE_COMMAND} -E copy_if_different
          "${CMAKE_CURRENT_SOURCE_DIR}/manifest.ini" "$<TARGET_FILE_DIR:tw_map_example>/manifest.ini"
  VERBATIM)
