# Nim generates C; ESP-IDF compiles and links it like any other component.
set(app $ENV{APP})
if(app STREQUAL "baseline")
  set(gen baseline.c)
elseif(NOT CMAKE_BUILD_EARLY_EXPANSION)
  file(REMOVE_RECURSE ${CMAKE_BINARY_DIR}/nimcache)
  separate_arguments(flags UNIX_COMMAND "$ENV{NIMFLAGS}")
  execute_process(COMMAND $ENV{NIM}/bin/nim c --hints:off --warnings:off --compileOnly --noMain:on --cpu:esp --os:freertos
    --mm:arc --threads:on --tlsEmulation:off -d:useMalloc -d:noSignalHandler --panics:on --exceptions:goto -d:release
    --path:.. --path:../../json ${flags} --nimcache:${CMAKE_BINARY_DIR}/nimcache ${CMAKE_CURRENT_LIST_DIR}/../${app}/app.nim
    WORKING_DIRECTORY ${CMAKE_CURRENT_LIST_DIR} COMMAND_ERROR_IS_FATAL ANY)
  file(GLOB gen ${CMAKE_BINARY_DIR}/nimcache/*.c)
endif()
if(app STREQUAL "proof" OR app STREQUAL "baseline")
  list(APPEND gen ref_pacifica.cpp)
elseif(app STREQUAL "errors")
  list(APPEND gen ring.c)
elseif("$ENV{NIMFLAGS}" MATCHES "lib=ajson")
  list(APPEND gen arduinojson.cpp)
endif()
idf_component_register(SRCS ${gen} INCLUDE_DIRS . $ENV{NIM}/lib $ENV{ARDUINOJSON}
  REQUIRES esp_http_server esp_eth nvs_flash esp_timer lwip esp_netif esp_event json protocol_examples_common)
separate_arguments(opt UNIX_COMMAND "$ENV{OPT}")
target_compile_options(${COMPONENT_LIB} PRIVATE -w ${opt})
