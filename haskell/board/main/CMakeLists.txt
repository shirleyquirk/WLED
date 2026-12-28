# programs.h comes from `make` in the folder above.
idf_component_register(SRCS main.c player.c INCLUDE_DIRS . ../../build REQUIRES esp_timer)
target_compile_options(${COMPONENT_LIB} PRIVATE -O3 -ffast-math -Wno-misleading-indentation -Wno-unused-variable)
