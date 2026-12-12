# Leisure Suit Larry 1 desktop remake (C11 + SDL3).
#
# SDL3 is found on the system if it is installed; otherwise CMake downloads
# and builds it (static) the first time. Nothing from the game is needed to build.
cmake_minimum_required(VERSION 3.16)
project(lsl1 C)

set(CMAKE_C_STANDARD 11)
set(CMAKE_C_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
  set(CMAKE_BUILD_TYPE Release)
endif()
set(LSL_VERSION "dev" CACHE STRING "The version the game says it is (--version)")

if(MSVC)
  add_compile_options(/W3 /D_CRT_SECURE_NO_WARNINGS)
else()
  add_compile_options(-Wall -Wextra -Wno-unused-parameter)
endif()

# The core has no SDL in it: files, resources, pictures, views, display drivers
# and the interpreter.
add_library(lslcore STATIC
  src/core/files.c
  src/core/resource.c
  src/core/drvtab.c
  src/core/picture.c
  src/core/view.c
  src/core/display.c
  src/core/agi.c
  src/core/logic.c
  src/core/cmds.c
  src/core/objs.c
  src/core/text.c
  src/core/trace.c
  src/core/sound.c
  src/core/font.c
  src/core/render.c
  src/core/herc.c
  src/core/synth.c
  src/core/save.c)
target_include_directories(lslcore PUBLIC src/core)
if(UNIX AND NOT APPLE)
  target_link_libraries(lslcore PUBLIC m)   # cos/sin for the composite colours
endif()

# Headless tools (no SDL), used by the checks in test/.
add_executable(lslshot tools/lslshot.c)
target_link_libraries(lslshot lslcore)
add_executable(lslrun tools/lslrun.c)
target_link_libraries(lslrun lslcore)

option(LSL_BUILD_GAME "Build the SDL3 game (turn off to build only the headless tools)" ON)
if(LSL_BUILD_GAME)
  find_package(SDL3 CONFIG QUIET)
  if(NOT SDL3_FOUND)
    message(STATUS "SDL3 not found on this system: downloading and building it")
    include(FetchContent)
    set(SDL_SHARED OFF CACHE BOOL "" FORCE)
    set(SDL_STATIC ON CACHE BOOL "" FORCE)
    set(SDL_TEST_LIBRARY OFF CACHE BOOL "" FORCE)
    FetchContent_Declare(SDL3
      GIT_REPOSITORY https://github.com/libsdl-org/SDL.git
      GIT_TAG release-3.2.26
      GIT_SHALLOW TRUE)
    FetchContent_MakeAvailable(SDL3)
  endif()

  # The app icon (icon/make_icons.py makes these from the title screen):
  # AppIcon.icns into lsl1.app/Contents/Resources on a Mac, lsl1.ico
  # through lsl1.rc into the .exe on Windows.
  set(LSL_ICON ${CMAKE_CURRENT_SOURCE_DIR}/icon/AppIcon.icns)
  set_source_files_properties(${LSL_ICON} PROPERTIES MACOSX_PACKAGE_LOCATION Resources)
  set(LSL_APP_SOURCES src/app/main.c)
  if(APPLE)
    list(APPEND LSL_APP_SOURCES ${LSL_ICON})
  elseif(WIN32)
    list(APPEND LSL_APP_SOURCES icon/lsl1.rc)
  endif()
  add_executable(lsl1 WIN32 MACOSX_BUNDLE ${LSL_APP_SOURCES})
  target_link_libraries(lsl1 lslcore SDL3::SDL3)
  target_compile_definitions(lsl1 PRIVATE LSL_VERSION="${LSL_VERSION}")
  set_target_properties(lsl1 PROPERTIES
    MACOSX_BUNDLE_BUNDLE_NAME "Leisure Suit Larry"
    MACOSX_BUNDLE_GUI_IDENTIFIER "com.bretthallen.lsl1"
    MACOSX_BUNDLE_ICON_FILE "AppIcon.icns"
    MACOSX_BUNDLE_BUNDLE_VERSION "${LSL_VERSION}"
    MACOSX_BUNDLE_SHORT_VERSION_STRING "${LSL_VERSION}")
endif()
