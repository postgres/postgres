/* Generated from french.sbl by Snowball 3.2.1 - https://snowballstem.org/ */

#include "stem_UTF_8_french.h"

#include <stddef.h>

#include "snowball_runtime.h"

#ifdef SNOWBALL_BIGENDIAN
#define S(W) ((0x##W & 0xff) << 8 | 0x##W >> 8)
#else
#define S(W) (0x##W)
#endif

#ifdef __cplusplus
extern "C" {
#endif
extern int french_UTF_8_stem(struct SN_env * z);
#ifdef __cplusplus
}
#endif

#define s_11 (s_0 + 1)
#define s_21 (s_8 + 1)
#define s_1 (s_9 + 2)
#define s_8 (s_7 + 1)
#define s_12 (s_5 + 1)
#define s_10 (s_17 + 1)
static const symbol s_0[] = { 'q', 'u' };
static const symbol s_2[] = { 'I' };
static const symbol s_3[] = { 'Y' };
static const symbol s_4[] = { 0xC3, 0xAB };
static const symbol s_5[] = { 'H', 'e', 'n', 't' };
static const symbol s_6[] = { 0xC3, 0xAF };
static const symbol s_7[] = { 'H', 'i', 'c' };
static const symbol s_24[] = { 'y' };
static const symbol s_9[] = { 'i', 'q', 'U' };
static const symbol s_22[] = { 0xC3, 0xA9 };
static const symbol s_23[] = { 0xC3, 0xA8 };
static const symbol s_13[] = { 'a', 't' };
static const symbol s_14[] = { 'e', 'u', 'x' };
static const symbol s_15[] = { 'a', 'b', 'l' };
static const symbol s_16[] = { 'e', 'a', 'u' };
static const symbol s_17[] = { 'a', 'l', 'o', 'g' };
static const symbol s_18[] = { 'o', 'u' };
static const symbol s_19[] = { 'a', 'n', 't' };
static const symbol s_20[] = { 0xC3, 0xA7 };

static const unsigned short a_0[] = {
    0x0000 , 0x7463 , 0x0014 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0018 , 0x0000 , 0x001B ,
    0x0000 , 0x0000 , 0x0000 , 0x001F , 0x0000 , 0x0002 , 0xC001 , S(6C6F),
    0x0000 , 0x6969 , 0xFFFF , 0x0000 , 0x0002 , 0xC001 , S(7261), 0x0000 ,
    0x0002 , 0xC001 , S(7061)
};

static const unsigned short a_1[] = {
    0x0007 , 0x5948 , 0x0014 , 0xFFFF , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0xFFFE ,
    0x0000 , 0x0000 , 0x0000 , 0xFFFD , 0x0006 , 0x6569 , 0xFFFC , 0xFFFB
};

static const unsigned short a_2[] = {
    0x0000 , 0x7655 , 0x0024 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0028 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x002C ,
    0x0034 , 0x0000 , 0x0000 , 0x0038 , 0x0000 , 0x0002 , 0xFFFD , S(7169),
    0x0000 , 0x0002 , 0xFFFD , S(6261), 0x0000 , 0x0002 , 0x0030 , S(A8C3),
    0x0000 , 0x4969 , 0xFFFC , 0xFFFC , 0x0000 , 0x0002 , 0xFFFE , S(7565),
    0x0000 , 0x6969 , 0xFFFF
};

static const unsigned short a_3[] = {
    0x0000 , 0x7663 , 0x0016 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0019 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x001E , 0x0000 , 0x6969 ,
    0xFFFE , 0x0000 , 0x0003 , 0xFFFF , S(6261), S(0069), 0x0000 , 0x6969 ,
    0xFFFD
};

static const unsigned short a_4[] = {
    0x0000 , 0xA965 , 0x0047 , 0x008D , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0090 , 0x0000 , 0x0000 , 0x0000 , 0x009F ,
    0x00A4 , 0x012D , 0x0000 , 0x0000 , 0x0000 , 0x013A , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0128 , 0x0000 ,
    0x7655 , 0x006B , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x006F ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x007C , 0x0000 , 0x0000 ,
    0x0081 , 0x0085 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0089 ,
    0x0085 , 0x0000 , 0x008D , 0x0000 , 0x0002 , 0xFFFF , S(7169), 0x0000 ,
    0x696E , 0x0073 , 0x0078 , 0x0000 , 0x0003 , 0xFFFE , S(7461), S(0072),
    0x0000 , 0x6165 , 0xFFFF , 0xFFFB , 0x0000 , 0x0003 , 0xFFFD , S(6F6C),
    S(0067), 0x0000 , 0x0002 , 0xFFFF , S(6261), 0x0000 , 0x0002 , 0xFFFF ,
    S(7369), 0x0000 , 0x0002 , 0xFFF4 , S(7565), 0x0000 , 0x6969 , 0xFFF8 ,
    0x0000 , 0x0002 , 0x0094 , S(6F69), 0x0000 , 0x7374 , 0x0098 , 0x009B ,
    0x0000 , 0x7575 , 0xFFFC , 0x0000 , 0x6175 , 0xFFFE , 0xFFFC , 0x0000 ,
    0x0004 , 0xFFFE , S(7461), S(7565), 0x0000 , 0xA965 , 0x00EB , 0x008D ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0113 ,
    0x0000 , 0x0000 , 0x0000 , 0x009F , 0x0000 , 0x011B , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0128 , 0x0000 , 0x7655 , 0x006B , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x010F , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x007C , 0x0000 , 0x0000 , 0x0081 , 0x0085 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0089 , 0x0085 , 0x0000 , 0x008D , 0x0000 ,
    0x696E , 0x0073 , 0x0078 , 0x0000 , 0x0002 , 0x0117 , S(6F69), 0x0000 ,
    0x7374 , 0x0098 , 0x009B , 0x0000 , 0x0003 , 0x0120 , S(656D), S(006E),
    0x0010 , 0x6565 , 0x0123 , 0x0006 , 0x0003 , 0xFFF3 , S(7369), S(0073),
    0x0000 , 0x0003 , 0xFFF9 , S(7469), S(00C3), 0x0000 , 0x0003 , 0x0132 ,
    S(656D), S(006E), 0x0010 , 0x656D , 0x0123 , 0x0136 , 0x0000 , 0x6165 ,
    0xFFF2 , 0xFFF1 , 0x0000 , 0x7575 , 0x013D , 0x0000 , 0x6F61 , 0x014E ,
    0x0000 , 0x0000 , 0x0000 , 0xFFFF , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0xFFF5 , 0x000A , 0x6565 ,
    0xFFF7
};

static const unsigned short a_5[] = {
    0x0000 , 0x7A61 , 0x001C , 0x0000 , 0x0000 , 0x0000 , 0x0020 , 0x0000 ,
    0x0000 , 0x0000 , 0x0038 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x003D , 0x0040 , 0x008B , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x011C , 0x0000 , 0x0002 , 0xFFFF , S(7269),
    0x0000 , 0x7469 , 0xFFFF , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x002E , 0x0032 , 0x0000 , 0x0002 ,
    0xFFFF , S(7369), 0x0000 , 0x0005 , 0xFFFF , S(7369), S(6173), S(006E),
    0x0001 , 0x0003 , 0xFFFF , S(7269), S(0061), 0x0000 , 0x6969 , 0xFFFF ,
    0x0000 , 0x7461 , 0x001C , 0x0000 , 0x0000 , 0x0000 , 0x0056 , 0x0000 ,
    0x0000 , 0x0000 , 0x0074 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x007B ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0032 , 0x0000 , 0x7469 ,
    0xFFFF , 0x0000 , 0x0000 , 0x0000 , 0x0064 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x002E , 0x0068 , 0x0000 , 0x0002 , 0xFFFF , S(AEC3),
    0x0000 , 0x6EAE , 0x006C , 0x0071 , 0x0000 , 0x0004 , 0xFFFF , S(7369),
    S(6173), 0x0000 , 0xC3C3 , 0xFFFF , 0x0001 , 0x6161 , 0x0077 , 0x0000 ,
    0x7273 , 0x003D , 0x002E , 0x0000 , 0x6F6F , 0x007E , 0x0000 , 0x7369 ,
    0x0077 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x003D , 0x002E , 0x0000 , 0xAE69 , 0x00D3 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x00D6 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0071 , 0x0001 , 0x6161 , 0x0077 , 0x0000 , 0x6F61 ,
    0x00E7 , 0x0000 , 0x0000 , 0x0000 , 0x00EC , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x001C , 0x0000 ,
    0x0003 , 0xFFFF , S(7369), S(0073), 0x0000 , 0x7349 , 0x0119 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x003D ,
    0x002E , 0x0000 , 0x6161 , 0x0077 , 0x0000 , 0x6565 , 0x007E
};

static const unsigned short a_6[] = {
    0x0000 , 0x6C76 , 0x0004 , 0x000C , 0x0000 , 0x6170 , 0xFFFF , 0x0008 ,
    0x0000 , 0x0002 , 0xC001 , S(A9C3), 0x0000 , 0x0002 , 0xC001 , S(7561)
};

static const unsigned short a_7[] = {
    0x0000 , 0xA961 , 0x004B , 0x0000 , 0x0000 , 0x0000 , 0x004F , 0x0000 ,
    0x0000 , 0x0000 , 0x0099 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x009C , 0x009F , 0x014E , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x01D0 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0096 , 0x0003 , 0x0002 , 0xFFFE , S(7265), 0x0000 ,
    0xA973 , 0x0088 , 0x0092 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0096 ,
    0x0000 , 0x6973 , 0x008C , 0x008F , 0x0000 , 0x6161 , 0xFFFC , 0x0000 ,
    0x6161 , 0xFFFD , 0x0000 , 0x0002 , 0xFFFD , S(6E61), 0x0000 , 0xC3C3 ,
    0xFFFE , 0x0000 , 0x6161 , 0x004B , 0x0000 , 0x6565 , 0xFFFE , 0x0000 ,
    0xA961 , 0x004B , 0x0000 , 0x0000 , 0x0000 , 0x00EA , 0x0000 , 0x0000 ,
    0x0000 , 0x0138 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x013F , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0092 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0096 , 0x0000 , 0xA96D , 0x0129 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x012D , 0x0131 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0096 , 0x0000 , 0x0002 , 0xFFFD , S(A2C3), 0x0000 , 0x6973 , 0x008C ,
    0x008F , 0x0000 , 0x6EA2 , 0x008F , 0x0135 , 0x0000 , 0xC3C3 , 0xFFFD ,
    0x0000 , 0x6161 , 0x013B , 0x0004 , 0x6572 , 0xFFFE , 0x009C , 0x0000 ,
    0x6F6F , 0x0142 , 0x0000 , 0x6972 , 0x0146 , 0x009C , 0x0001 , 0x7273 ,
    0x009C , 0x014A , 0x0000 , 0x0002 , 0xFFFD , S(7361), 0x0000 , 0xA269 ,
    0x0099 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x018A , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0135 , 0x0000 , 0x6F61 , 0xFFFD , 0x0000 , 0x0000 , 0x0000 ,
    0x019B , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x01CC , 0x0000 , 0x7349 , 0x0099 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x01C8 , 0x014A ,
    0x0000 , 0x0002 , 0xFFFE , S(A8C3), 0x0000 , 0x0002 , 0xFFFE , S(7265),
    0x0000 , 0x6565 , 0x01D3 , 0x0002 , 0x6972 , 0x01D7 , 0x009C , 0x0002 ,
    0x7273 , 0x009C , 0x014A
};

static const unsigned short a_8[] = {
    0x0000 , 0x7265 , 0x0010 , 0x0000 , 0x0000 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x0000 , 0x0019 , 0x0000 , 0x0000 , 0x0000 , 0x001D ,
    0x0003 , 0x0003 , 0x0015 , S(A8C3), S(0072), 0x0000 , 0x4969 , 0xFFFE ,
    0xFFFE , 0x0000 , 0x0002 , 0xFFFF , S(6F69), 0x0000 , 0x6565 , 0x0015
};

static const unsigned short a_9[] = {
    0x0000 , 0x746C , 0x000B , 0x0000 , 0x0015 , 0x0000 , 0x0000 , 0x0000 ,
    0x0000 , 0x0000 , 0x001C , 0x0000 , 0x6C6C , 0x000E , 0x0000 , 0x6569 ,
    0xC001 , 0x0012 , 0x0000 , 0x6565 , 0xC001 , 0x0000 , 0x6E6E , 0x0018 ,
    0x0000 , 0x656F , 0xC001 , 0xC001 , 0x0000 , 0x0002 , 0xC001 , S(7465)
};

static const unsigned char g_v[] = { 17, 65, 16, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 128, 130, 103, 8, 5 };

static const unsigned char g_oux_ending[] = { 65, 85 };

static const unsigned char g_elision_char[] = { 131, 14, 131 };

static const unsigned char g_keep_with_s[] = { 1, 65, 20, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 128 };

extern int french_UTF_8_stem(struct SN_env * z) {
    int among_var;
    int i_p2;
    int i_p1;
    int i_pV;
    {
        int v_1 = z->c;
        z->bra = z->c;
        do {
            if (in_grouping_U(z, g_elision_char, 99, 122, 0)) goto lab1;
            break;
        lab1:
            if (!(eq_s(z, 2, s_0))) goto lab0;
        } while (0);
        if (z->c == z->l || z->p[z->c] != '\'') goto lab0;
        z->c++;
        z->ket = z->c;
        if (z->c >= z->l) goto lab0;
        {
            int ret = slice_del(z);
            if (ret < 0) return ret;
        }
    lab0:
        z->c = v_1;
    }
    {
        int v_2 = z->c;
        while (1) {
            int v_3 = z->c;
            while (1) {
                int v_4 = z->c;
                do {
                    int v_5 = z->c;
                    if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab5;
                    z->bra = z->c;
                    do {
                        int v_6 = z->c;
                        if (z->c == z->l || z->p[z->c] != 'u') goto lab6;
                        z->c++;
                        z->ket = z->c;
                        if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab6;
                        {
                            int ret = slice_from_s(z, 1, s_1);
                            if (ret < 0) return ret;
                        }
                        break;
                    lab6:
                        z->c = v_6;
                        if (z->c == z->l || z->p[z->c] != 'i') goto lab7;
                        z->c++;
                        z->ket = z->c;
                        if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab7;
                        {
                            int ret = slice_from_s(z, 1, s_2);
                            if (ret < 0) return ret;
                        }
                        break;
                    lab7:
                        z->c = v_6;
                        if (z->c == z->l || z->p[z->c] != 'y') goto lab5;
                        z->c++;
                        z->ket = z->c;
                        {
                            int ret = slice_from_s(z, 1, s_3);
                            if (ret < 0) return ret;
                        }
                    } while (0);
                    break;
                lab5:
                    z->c = v_5;
                    z->bra = z->c;
                    if (!(eq_s(z, 2, s_4))) goto lab8;
                    z->ket = z->c;
                    {
                        int ret = slice_from_s(z, 2, s_5);
                        if (ret < 0) return ret;
                    }
                    break;
                lab8:
                    z->c = v_5;
                    z->bra = z->c;
                    if (!(eq_s(z, 2, s_6))) goto lab9;
                    z->ket = z->c;
                    {
                        int ret = slice_from_s(z, 2, s_7);
                        if (ret < 0) return ret;
                    }
                    break;
                lab9:
                    z->c = v_5;
                    z->bra = z->c;
                    if (z->c == z->l || z->p[z->c] != 'y') goto lab10;
                    z->c++;
                    z->ket = z->c;
                    if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab10;
                    {
                        int ret = slice_from_s(z, 1, s_3);
                        if (ret < 0) return ret;
                    }
                    break;
                lab10:
                    z->c = v_5;
                    if (z->c == z->l || z->p[z->c] != 'q') goto lab4;
                    z->c++;
                    z->bra = z->c;
                    if (z->c == z->l || z->p[z->c] != 'u') goto lab4;
                    z->c++;
                    z->ket = z->c;
                    {
                        int ret = slice_from_s(z, 1, s_1);
                        if (ret < 0) return ret;
                    }
                } while (0);
                z->c = v_4;
                break;
            lab4:
                z->c = v_4;
                {
                    int ret = skip_utf8(z->p, z->c, z->l, 1);
                    if (ret < 0) goto lab3;
                    z->c = ret;
                }
            }
            continue;
        lab3:
            z->c = v_3;
            break;
        }
        z->c = v_2;
    }
    i_pV = z->l;
    i_p1 = z->l;
    i_p2 = z->l;
    {
        int v_7 = z->c;
        do {
            int v_8 = z->c;
            if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab13;
            if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab13;
            {
                int ret = skip_utf8(z->p, z->c, z->l, 1);
                if (ret < 0) goto lab13;
                z->c = ret;
            }
            break;
        lab13:
            z->c = v_8;
            if (z->c + 1 >= z->l || z->p[z->c + 1] >> 5 != 3 || !((33282 >> (z->p[z->c + 1] & 0x1f)) & 1)) goto lab14;
            among_var = find_among(z, a_0);
            if (!among_var) goto lab14;
            switch (among_var) {
                case 1:
                    if (in_grouping_U(z, g_v, 97, 251, 0)) goto lab14;
                    break;
            }
            break;
        lab14:
            z->c = v_8;
            {
                int ret = skip_utf8(z->p, z->c, z->l, 1);
                if (ret < 0) goto lab12;
                z->c = ret;
            }
            {
                int ret = out_grouping_U(z, g_v, 97, 251, 1);
                if (ret < 0) goto lab12;
                z->c += ret;
            }
        } while (0);
        i_pV = z->c;
    lab12:
        z->c = v_7;
    }
    {
        int v_9 = z->c;
        {
            int ret = out_grouping_U(z, g_v, 97, 251, 1);
            if (ret < 0) goto lab15;
            z->c += ret;
        }
        {
            int ret = in_grouping_U(z, g_v, 97, 251, 1);
            if (ret < 0) goto lab15;
            z->c += ret;
        }
        i_p1 = z->c;
        {
            int ret = out_grouping_U(z, g_v, 97, 251, 1);
            if (ret < 0) goto lab15;
            z->c += ret;
        }
        {
            int ret = in_grouping_U(z, g_v, 97, 251, 1);
            if (ret < 0) goto lab15;
            z->c += ret;
        }
        i_p2 = z->c;
    lab15:
        z->c = v_9;
    }
    z->lb = z->c; z->c = z->l;
    {
        int v_10 = z->l - z->c;
        do {
            int v_11 = z->l - z->c;
            {
                int v_12 = z->l - z->c;
                do {
                    int v_13 = z->l - z->c;
                    z->ket = z->c;
                    among_var = find_among_b(z, a_4);
                    if (!among_var) goto lab18;
                    z->bra = z->c;
                    switch (among_var) {
                        case 1:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 2:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            {
                                int v_14 = z->l - z->c;
                                z->ket = z->c;
                                if (!(eq_s_b(z, 2, s_8))) { z->c = z->l - v_14; goto lab19; }
                                z->bra = z->c;
                                do {
                                    int v_15 = z->l - z->c;
                                    if (i_p2 > z->c) goto lab20;
                                    {
                                        int ret = slice_del(z);
                                        if (ret < 0) return ret;
                                    }
                                    break;
                                lab20:
                                    z->c = z->l - v_15;
                                    {
                                        int ret = slice_from_s(z, 3, s_9);
                                        if (ret < 0) return ret;
                                    }
                                } while (0);
                            lab19:
                                ;
                            }
                            break;
                        case 3:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 3, s_10);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 4:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 1, s_11);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 5:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 3, s_12);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 6:
                            if (i_pV > z->c) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            {
                                int v_16 = z->l - z->c;
                                z->ket = z->c;
                                among_var = find_among_b(z, a_2);
                                if (!among_var) { z->c = z->l - v_16; goto lab21; }
                                z->bra = z->c;
                                switch (among_var) {
                                    case 1:
                                        if (i_p2 > z->c) { z->c = z->l - v_16; goto lab21; }
                                        {
                                            int ret = slice_del(z);
                                            if (ret < 0) return ret;
                                        }
                                        z->ket = z->c;
                                        if (!(eq_s_b(z, 2, s_13))) { z->c = z->l - v_16; goto lab21; }
                                        z->bra = z->c;
                                        if (i_p2 > z->c) { z->c = z->l - v_16; goto lab21; }
                                        {
                                            int ret = slice_del(z);
                                            if (ret < 0) return ret;
                                        }
                                        break;
                                    case 2:
                                        do {
                                            int v_17 = z->l - z->c;
                                            if (i_p2 > z->c) goto lab22;
                                            {
                                                int ret = slice_del(z);
                                                if (ret < 0) return ret;
                                            }
                                            break;
                                        lab22:
                                            z->c = z->l - v_17;
                                            if (i_p1 > z->c) { z->c = z->l - v_16; goto lab21; }
                                            {
                                                int ret = slice_from_s(z, 3, s_14);
                                                if (ret < 0) return ret;
                                            }
                                        } while (0);
                                        break;
                                    case 3:
                                        if (i_p2 > z->c) { z->c = z->l - v_16; goto lab21; }
                                        {
                                            int ret = slice_del(z);
                                            if (ret < 0) return ret;
                                        }
                                        break;
                                    case 4:
                                        if (i_pV > z->c) { z->c = z->l - v_16; goto lab21; }
                                        {
                                            int ret = slice_from_s(z, 1, s_8);
                                            if (ret < 0) return ret;
                                        }
                                        break;
                                }
                            lab21:
                                ;
                            }
                            break;
                        case 7:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            {
                                int v_18 = z->l - z->c;
                                z->ket = z->c;
                                if (z->c - 1 <= z->lb || z->p[z->c - 1] >> 5 != 3 || !((4198408 >> (z->p[z->c - 1] & 0x1f)) & 1)) { z->c = z->l - v_18; goto lab23; }
                                among_var = find_among_b(z, a_3);
                                if (!among_var) { z->c = z->l - v_18; goto lab23; }
                                z->bra = z->c;
                                switch (among_var) {
                                    case 1:
                                        do {
                                            int v_19 = z->l - z->c;
                                            if (i_p2 > z->c) goto lab24;
                                            {
                                                int ret = slice_del(z);
                                                if (ret < 0) return ret;
                                            }
                                            break;
                                        lab24:
                                            z->c = z->l - v_19;
                                            {
                                                int ret = slice_from_s(z, 3, s_15);
                                                if (ret < 0) return ret;
                                            }
                                        } while (0);
                                        break;
                                    case 2:
                                        do {
                                            int v_20 = z->l - z->c;
                                            if (i_p2 > z->c) goto lab25;
                                            {
                                                int ret = slice_del(z);
                                                if (ret < 0) return ret;
                                            }
                                            break;
                                        lab25:
                                            z->c = z->l - v_20;
                                            {
                                                int ret = slice_from_s(z, 3, s_9);
                                                if (ret < 0) return ret;
                                            }
                                        } while (0);
                                        break;
                                    case 3:
                                        if (i_p2 > z->c) { z->c = z->l - v_18; goto lab23; }
                                        {
                                            int ret = slice_del(z);
                                            if (ret < 0) return ret;
                                        }
                                        break;
                                }
                            lab23:
                                ;
                            }
                            break;
                        case 8:
                            if (i_p2 > z->c) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            {
                                int v_21 = z->l - z->c;
                                z->ket = z->c;
                                if (!(eq_s_b(z, 2, s_13))) { z->c = z->l - v_21; goto lab26; }
                                z->bra = z->c;
                                if (i_p2 > z->c) { z->c = z->l - v_21; goto lab26; }
                                {
                                    int ret = slice_del(z);
                                    if (ret < 0) return ret;
                                }
                                z->ket = z->c;
                                if (!(eq_s_b(z, 2, s_8))) { z->c = z->l - v_21; goto lab26; }
                                z->bra = z->c;
                                do {
                                    int v_22 = z->l - z->c;
                                    if (i_p2 > z->c) goto lab27;
                                    {
                                        int ret = slice_del(z);
                                        if (ret < 0) return ret;
                                    }
                                    break;
                                lab27:
                                    z->c = z->l - v_22;
                                    {
                                        int ret = slice_from_s(z, 3, s_9);
                                        if (ret < 0) return ret;
                                    }
                                } while (0);
                            lab26:
                                ;
                            }
                            break;
                        case 9:
                            {
                                int ret = slice_from_s(z, 3, s_16);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 10:
                            if (i_p1 > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 2, s_17);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 11:
                            if (in_grouping_b_U(z, g_oux_ending, 98, 112, 0)) goto lab18;
                            {
                                int ret = slice_from_s(z, 2, s_18);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 12:
                            do {
                                int v_23 = z->l - z->c;
                                if (i_p2 > z->c) goto lab28;
                                {
                                    int ret = slice_del(z);
                                    if (ret < 0) return ret;
                                }
                                break;
                            lab28:
                                z->c = z->l - v_23;
                                if (i_p1 > z->c) goto lab18;
                                {
                                    int ret = slice_from_s(z, 3, s_14);
                                    if (ret < 0) return ret;
                                }
                            } while (0);
                            break;
                        case 13:
                            if (i_p1 > z->c) goto lab18;
                            if (out_grouping_b_U(z, g_v, 97, 251, 0)) goto lab18;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 14:
                            if (i_pV > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 3, s_19);
                                if (ret < 0) return ret;
                            }
                            goto lab18;
                            break;
                        case 15:
                            if (i_pV > z->c) goto lab18;
                            {
                                int ret = slice_from_s(z, 3, s_12);
                                if (ret < 0) return ret;
                            }
                            goto lab18;
                            break;
                        case 16:
                            {
                                int v_24 = z->l - z->c;
                                if (in_grouping_b_U(z, g_v, 97, 251, 0)) goto lab18;
                                if (i_pV > z->c) goto lab18;
                                z->c = z->l - v_24;
                            }
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            goto lab18;
                            break;
                    }
                    break;
                lab18:
                    z->c = z->l - v_13;
                    {
                        int v_25;
                        if (z->c < i_pV) goto lab29;
                        v_25 = z->lb; z->lb = i_pV;
                        z->ket = z->c;
                        if (z->c <= z->lb || z->p[z->c - 1] >> 5 != 3 || !((68944418 >> (z->p[z->c - 1] & 0x1f)) & 1)) { z->lb = v_25; goto lab29; }
                        if (!find_among_b(z, a_5)) { z->lb = v_25; goto lab29; }
                        z->bra = z->c;
                        if (z->c <= z->lb || z->p[z->c - 1] != 'H') goto lab30;
                        z->c--;
                        { z->lb = v_25; goto lab29; }
                    lab30:
                        if (out_grouping_b_U(z, g_v, 97, 251, 0)) { z->lb = v_25; goto lab29; }
                        {
                            int ret = slice_del(z);
                            if (ret < 0) return ret;
                        }
                        z->lb = v_25;
                    }
                    break;
                lab29:
                    z->c = z->l - v_13;
                    {
                        int v_26;
                        if (z->c < i_pV) goto lab17;
                        v_26 = z->lb; z->lb = i_pV;
                        z->ket = z->c;
                        among_var = find_among_b(z, a_7);
                        if (!among_var) { z->lb = v_26; goto lab17; }
                        z->bra = z->c;
                        z->lb = v_26;
                    }
                    switch (among_var) {
                        case 1:
                            if (i_p2 > z->c) goto lab17;
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 2:
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 3:
                            {
                                int v_27 = z->l - z->c;
                                if (z->c <= z->lb || z->p[z->c - 1] != 'e') { z->c = z->l - v_27; goto lab31; }
                                z->c--;
                                if (i_pV > z->c) { z->c = z->l - v_27; goto lab31; }
                                z->bra = z->c;
                            lab31:
                                ;
                            }
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                        case 4:
                            {
                                int v_28 = z->l - z->c;
                                if (z->c - 1 <= z->lb || (z->p[z->c - 1] != 108 && z->p[z->c - 1] != 118)) goto lab32;
                                among_var = find_among_b(z, a_6);
                                if (!among_var) goto lab32;
                                switch (among_var) {
                                    case 1:
                                        {
                                            int ret = skip_b_utf8(z->p, z->c, z->lb, 1);
                                            if (ret < 0) goto lab32;
                                            z->c = ret;
                                        }
                                        if (z->c > z->lb) goto lab32;
                                        break;
                                }
                                goto lab17;
                            lab32:
                                z->c = z->l - v_28;
                            }
                            {
                                int ret = slice_del(z);
                                if (ret < 0) return ret;
                            }
                            break;
                    }
                } while (0);
                z->c = z->l - v_12;
                {
                    int v_29 = z->l - z->c;
                    z->ket = z->c;
                    do {
                        int v_30 = z->l - z->c;
                        if (z->c <= z->lb || z->p[z->c - 1] != 'Y') goto lab34;
                        z->c--;
                        z->bra = z->c;
                        {
                            int ret = slice_from_s(z, 1, s_8);
                            if (ret < 0) return ret;
                        }
                        break;
                    lab34:
                        z->c = z->l - v_30;
                        if (!(eq_s_b(z, 2, s_20))) { z->c = z->l - v_29; goto lab33; }
                        z->bra = z->c;
                        {
                            int ret = slice_from_s(z, 1, s_21);
                            if (ret < 0) return ret;
                        }
                    } while (0);
                lab33:
                    ;
                }
            }
            break;
        lab17:
            z->c = z->l - v_11;
            {
                int v_31 = z->l - z->c;
                z->ket = z->c;
                if (z->c <= z->lb || z->p[z->c - 1] != 's') { z->c = z->l - v_31; goto lab35; }
                z->c--;
                z->bra = z->c;
                {
                    int v_32 = z->l - z->c;
                    do {
                        if (!(eq_s_b(z, 2, s_7))) goto lab36;
                        break;
                    lab36:
                        if (out_grouping_b_U(z, g_keep_with_s, 97, 232, 0)) { z->c = z->l - v_31; goto lab35; }
                    } while (0);
                    z->c = z->l - v_32;
                }
                {
                    int ret = slice_del(z);
                    if (ret < 0) return ret;
                }
            lab35:
                ;
            }
            {
                int v_33;
                if (z->c < i_pV) goto lab16;
                v_33 = z->lb; z->lb = i_pV;
                z->ket = z->c;
                if (z->c <= z->lb || z->p[z->c - 1] >> 5 != 3 || !((278560 >> (z->p[z->c - 1] & 0x1f)) & 1)) { z->lb = v_33; goto lab16; }
                among_var = find_among_b(z, a_8);
                if (!among_var) { z->lb = v_33; goto lab16; }
                z->bra = z->c;
                switch (among_var) {
                    case 1:
                        if (i_p2 > z->c) { z->lb = v_33; goto lab16; }
                        do {
                            if (z->c <= z->lb || z->p[z->c - 1] != 's') goto lab37;
                            z->c--;
                            break;
                        lab37:
                            if (z->c <= z->lb || z->p[z->c - 1] != 't') { z->lb = v_33; goto lab16; }
                            z->c--;
                        } while (0);
                        {
                            int ret = slice_del(z);
                            if (ret < 0) return ret;
                        }
                        break;
                    case 2:
                        {
                            int ret = slice_from_s(z, 1, s_8);
                            if (ret < 0) return ret;
                        }
                        break;
                    case 3:
                        {
                            int ret = slice_del(z);
                            if (ret < 0) return ret;
                        }
                        break;
                }
                z->lb = v_33;
            }
        } while (0);
    lab16:
        z->c = z->l - v_10;
    }
    {
        int v_34 = z->l - z->c;
        {
            int v_35 = z->l - z->c;
            if (z->c - 2 <= z->lb || z->p[z->c - 1] >> 5 != 3 || !((1069056 >> (z->p[z->c - 1] & 0x1f)) & 1)) goto lab38;
            if (!find_among_b(z, a_9)) goto lab38;
            z->c = z->l - v_35;
        }
        z->ket = z->c;
        {
            int ret = skip_b_utf8(z->p, z->c, z->lb, 1);
            if (ret < 0) goto lab38;
            z->c = ret;
        }
        z->bra = z->c;
        {
            int ret = slice_del(z);
            if (ret < 0) return ret;
        }
    lab38:
        z->c = z->l - v_34;
    }
    {
        int v_36 = z->l - z->c;
        {
            int v_37 = 1;
            while (1) {
                if (out_grouping_b_U(z, g_v, 97, 251, 0)) goto lab40;
                v_37--;
                continue;
            lab40:
                break;
            }
            if (v_37 > 0) goto lab39;
        }
        z->ket = z->c;
        do {
            if (!(eq_s_b(z, 2, s_22))) goto lab41;
            break;
        lab41:
            if (!(eq_s_b(z, 2, s_23))) goto lab39;
        } while (0);
        z->bra = z->c;
        {
            int ret = slice_from_s(z, 1, s_12);
            if (ret < 0) return ret;
        }
    lab39:
        z->c = z->l - v_36;
    }
    z->c = z->lb;
    {
        int v_38 = z->c;
        while (1) {
            int v_39 = z->c;
            z->bra = z->c;
            if (z->c >= z->l || z->p[z->c + 0] >> 5 != 2 || !((35652352 >> (z->p[z->c + 0] & 0x1f)) & 1)) among_var = 7; else
            among_var = find_among(z, a_1);
            z->ket = z->c;
            switch (among_var) {
                case 1:
                    {
                        int ret = slice_from_s(z, 1, s_8);
                        if (ret < 0) return ret;
                    }
                    break;
                case 2:
                    {
                        int ret = slice_from_s(z, 1, s_11);
                        if (ret < 0) return ret;
                    }
                    break;
                case 3:
                    {
                        int ret = slice_from_s(z, 1, s_24);
                        if (ret < 0) return ret;
                    }
                    break;
                case 4:
                    {
                        int ret = slice_from_s(z, 2, s_4);
                        if (ret < 0) return ret;
                    }
                    break;
                case 5:
                    {
                        int ret = slice_from_s(z, 2, s_6);
                        if (ret < 0) return ret;
                    }
                    break;
                case 6:
                    {
                        int ret = slice_del(z);
                        if (ret < 0) return ret;
                    }
                    break;
                case 7:
                    {
                        int ret = skip_utf8(z->p, z->c, z->l, 1);
                        if (ret < 0) goto lab43;
                        z->c = ret;
                    }
                    break;
            }
            continue;
        lab43:
            z->c = v_39;
            break;
        }
        z->c = v_38;
    }
    return 1;
}
