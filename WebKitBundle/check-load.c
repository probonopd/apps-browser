/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Loads a library with every symbol bound, so that a bundled WebKit that does
 * not fit this system's GNUstep and libraries fails the build instead of
 * Browser's start. */

#include <dlfcn.h>
#include <stdio.h>

int
main(int argc, char **argv)
{
  if (argc != 2)
    {
      fprintf(stderr, "usage: %s library\n", argv[0]);
      return 2;
    }
  if (dlopen(argv[1], RTLD_NOW | RTLD_LOCAL) == NULL)
    {
      fprintf(stderr, "%s\n", dlerror());
      return 1;
    }
  return 0;
}
