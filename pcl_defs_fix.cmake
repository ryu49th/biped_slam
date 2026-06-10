
# --- appended patch: sanitize PCL_DEFINITIONS ---
# PCL 1.8 on bionic emits a leading empty/whitespace element in PCL_DEFINITIONS,
# which becomes a malformed "-D" flag (error: macro names must be identifiers)
# when applied via add_definitions()/ament_target_dependencies(). Strip empties.
set(_PCL_DEFS_CLEAN "")
foreach(_d ${PCL_DEFINITIONS})
  string(STRIP "${_d}" _d)
  if(NOT "${_d}" STREQUAL "")
    list(APPEND _PCL_DEFS_CLEAN "${_d}")
  endif()
endforeach()
set(PCL_DEFINITIONS "${_PCL_DEFS_CLEAN}")

# Remove the python2.7 include dir (pulled in via PCL's VTK component). It
# leaks into the rosidl_generator_py (Python 3) extension build for the custom
# messages and makes numpy grab Python 2.7's Python.h -> 'Py_hash_t' undefined.
set(_PCL_INC_CLEAN "")
foreach(_i ${PCL_INCLUDE_DIRS})
  if(NOT "${_i}" MATCHES "python2")
    list(APPEND _PCL_INC_CLEAN "${_i}")
  endif()
endforeach()
set(PCL_INCLUDE_DIRS "${_PCL_INC_CLEAN}")
