// The certificate authorities the rig accepts, read straight from flash.
#include "roots.h"
extern const unsigned char roots_der[], roots_end[];
__asm__(".section .rodata.roots\n.global roots_der, roots_end\nroots_der: .incbin \"roots.der\"\nroots_end:\n.previous");

bool roots_load(mbedtls_x509_crt *to) {
  mbedtls_x509_crt_init(to);
  for (const unsigned char *p = roots_der; p < roots_end;) {
    int n = 4 + (p[2] << 8 | p[3]);         // each starts 30 82 and its length
    if (mbedtls_x509_crt_parse_der_nocopy(to, p, n)) return false;
    p += n;
  }
  return true;
}
