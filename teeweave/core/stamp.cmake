# 高级原生接口锁定当前客户端。只有构建输入改变才分配新标识。
include("${CMAKE_CURRENT_LIST_DIR}/../version.cmake")
string(RANDOM LENGTH 24 ALPHABET "0123456789abcdef" BUILD_ID)
file(MAKE_DIRECTORY "${OUT}/teeweave")
file(WRITE "${OUT}/teeweave/build.h"
  "#pragma once\n#define TW_BUILD_ID \"tw-${BUILD_ID}\"\n"
  "#define TW_VERSION \"${TW_VERSION}\"\n#define TW_DDNET_VERSION \"${UPSTREAM}\"\n")
file(WRITE "${OUT}/build-id.txt" "tw-${BUILD_ID}\n")
