# 客户端产品版本与上游 DDNet、插件 ABI 分别演进。
set(TW_VERSION "0.1.0-dev")

function(tw_configure_client_version)
  if(NOT TW_VERSION MATCHES "^([0-9]+)[.]([0-9]+)[.]([0-9]+)")
    message(FATAL_ERROR "Invalid TeeWeave version")
  endif()
  set(VERSION_MAJOR "${CMAKE_MATCH_1}")
  set(VERSION_MINOR "${CMAKE_MATCH_2}")
  set(VERSION_PATCH "${CMAKE_MATCH_3}")
  set(VERSION "${TW_VERSION}")
  configure_file("other/versioninfo/versioninfo.rc.in" "client.versioninfo.rc")
endfunction()
