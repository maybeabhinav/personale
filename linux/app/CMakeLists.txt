cmake_minimum_required(VERSION 3.21)
project(personale-app VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Svg Test)
qt_standard_project_setup(REQUIRES 6.8)

file(GLOB qml_files RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml)
file(GLOB icon_files RELATIVE ${CMAKE_CURRENT_SOURCE_DIR} CONFIGURE_DEPENDS assets/icons/*.svg)
set_source_files_properties(qml/Theme.qml qml/Format.qml qml/Session.qml qml/Billing.qml qml/Paper.qml qml/Rules.qml qml/Given.qml qml/Entries.qml qml/Apps.qml qml/FocusTimer.qml qml/Work.qml qml/Tracking.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
foreach(file ${qml_files})
  get_filename_component(name ${file} NAME)
  set_source_files_properties(${file} PROPERTIES QT_RESOURCE_ALIAS ${name})
endforeach()

qt_add_library(personale_core STATIC)
qt_add_qml_module(personale_core
  URI Personale
  VERSION 1.0
  RESOURCE_PREFIX /
  OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/Personale
  QML_FILES ${qml_files}
  RESOURCES ${icon_files} assets/InterVariable.ttf share/personale.svg
  SOURCES
    src/api.h src/api.cpp
    src/desktop.h src/desktop.cpp
    src/icons.h src/icons.cpp
    src/rows.h src/rows.cpp
    src/settings.h src/settings.cpp
    src/snapshot.h src/snapshot.cpp
)
set_target_properties(personale_core PROPERTIES UNITY_BUILD ON UNITY_BUILD_BATCH_SIZE 12)
target_include_directories(personale_core PUBLIC src)
target_compile_options(personale_core PRIVATE -Wall -Wextra)
target_compile_definitions(personale_core PRIVATE EXTENSION_FOLDER="${CMAKE_CURRENT_SOURCE_DIR}/../../extension")
target_link_libraries(personale_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus Qt6::Svg)

qt_add_executable(personale-app src/main.cpp)
target_compile_definitions(personale-app PRIVATE APP_VERSION="${PROJECT_VERSION}")
target_link_libraries(personale-app PRIVATE personale_core personale_coreplugin)

enable_testing()
qt_add_executable(personale-app-tests
  tests/main.cpp tests/app_test.h
  tests/start_tests.cpp tests/today_tests.cpp tests/rules_tests.cpp
  tests/billing_tests.cpp tests/switch_tests.cpp tests/activity_tests.cpp tests/shell_tests.cpp tests/tracking_tests.cpp tests/trust_tests.cpp tests/evidence_tests.cpp tests/live_tests.cpp tests/notification_tests.cpp)
target_link_libraries(personale-app-tests PRIVATE personale_core personale_coreplugin Qt6::Test)
add_test(NAME personale-app-tests COMMAND personale-app-tests)
set_tests_properties(personale-app-tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
foreach(key Q W)
    add_test(NAME closes-with-ctrl-${key} COMMAND personale-app)
    set_tests_properties(closes-with-ctrl-${key} PROPERTIES TIMEOUT 10 ENVIRONMENT
        "QT_QPA_PLATFORM=offscreen;DBUS_SESSION_BUS_ADDRESS=disabled:;PERSONALE_BASE_URL=http://127.0.0.1:9;OMARCHY_LOOK_SCREENSHOT=/dev/null;OMARCHY_LOOK_KEYS=Ctrl+${key};OMARCHY_LOOK_DELAY_MS=60000")
endforeach()

include(GNUInstallDirs)
install(TARGETS personale-app RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/personale.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/personale.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
