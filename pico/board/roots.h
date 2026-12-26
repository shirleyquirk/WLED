#pragma once
#include <stdbool.h>
#include "mbedtls/x509_crt.h"
bool roots_load(mbedtls_x509_crt *to);
