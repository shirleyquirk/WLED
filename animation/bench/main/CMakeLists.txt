if(NOT CMAKE_BUILD_EARLY_EXPANSION)
  execute_process(COMMAND $ENV{NIM}/bin/nim c --hints:off --compileOnly --noMain:on --cpu:esp --os:freertos
    --mm:arc --threads:on --tlsEmulation:off -d:useMalloc -d:noSignalHandler --panics:on --exceptions:goto
    -d:danger -d:MaxCells=900 --nimcache:${CMAKE_BINARY_DIR}/nimcache --path:${CMAKE_CURRENT_LIST_DIR}/../.. ${CMAKE_CURRENT_LIST_DIR}/../bench.nim
    COMMAND_ERROR_IS_FATAL ANY)
endif()
file(GLOB gen ${CMAKE_BINARY_DIR}/nimcache/*.c)
idf_component_register(SRCS ${gen} INCLUDE_DIRS . $ENV{NIM}/lib REQUIRES esp_timer)
target_compile_options(${COMPONENT_LIB} PRIVATE -w -O3)
