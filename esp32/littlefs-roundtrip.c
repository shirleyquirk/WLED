#include "lfs.h"
#include <stdio.h>
#include <string.h>
#define BS 4096
#define BC 240
static unsigned char d[BS*BC];
static int rd(const struct lfs_config*c,lfs_block_t b,lfs_off_t o,void*p,lfs_size_t n){memcpy(p,d+b*BS+o,n);return 0;}
static int pr(const struct lfs_config*c,lfs_block_t b,lfs_off_t o,const void*p,lfs_size_t n){memcpy(d+b*BS+o,p,n);return 0;}
static int er(const struct lfs_config*c,lfs_block_t b){memset(d+b*BS,255,BS);return 0;}
static int sy(const struct lfs_config*c){return 0;}
static struct lfs_config cfg(unsigned v){struct lfs_config c={.read=rd,.prog=pr,.erase=er,.sync=sy,.read_size=128,.prog_size=128,.block_size=BS,.block_count=BC,.cache_size=512,.lookahead_size=128,.block_cycles=512,.name_max=64,.disk_version=v};return c;}
static int sess(unsigned v,const char*wr,const char*who){lfs_t l;struct lfs_config c=cfg(v);int e=lfs_mount(&l,&c);if(e){printf("  %-22s mount error %d (WLED then formats: settings gone)\n",who,e);return e;}
 char b[64]={0};lfs_file_t f;if(!lfs_file_open(&l,&f,"cfg.json",LFS_O_RDONLY)){lfs_file_read(&l,&f,b,63);lfs_file_close(&l,&f);}printf("  %-22s mounts, cfg.json = %s\n",who,b);
 if(wr){lfs_file_open(&l,&f,"cfg.json",LFS_O_WRONLY|LFS_O_CREAT|LFS_O_TRUNC);lfs_file_write(&l,&f,wr,strlen(wr));lfs_file_close(&l,&f);}
 lfs_unmount(&l);return 0;}
int main(){unsigned nv[]={0x00020001,0x00020000};const char*n[]={"new firmware (v2.1)","new firmware (v2.0)"};
 for(int i=0;i<2;i++){printf("%s\n",i?"driver pinned to disk format 2.0:":"driver left at its default, disk format 2.1:");memset(d,255,sizeof d);lfs_t l;struct lfs_config c=cfg(0x00020000);lfs_format(&l,&c);
 sess(0x00020000,"{stock}","stock (v2.0)");sess(nv[i],"{edited}",n[i]);sess(0x00020000,0,"stock again (v2.0)");}}
