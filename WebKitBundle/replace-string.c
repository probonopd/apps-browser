/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Replaces a string in a prebuilt library so it can run from inside
 * Browser.app without being rebuilt (fetch-webkit.sh says which and why).
 * Only whole NUL-terminated strings match, so a longer string that starts the
 * same is left alone. The replacement is no longer than the original and
 * padded with NULs; the number of strings replaced goes to stdout. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int
main(int argc, char **argv)
{
  FILE *f;
  char *data;
  const char *from, *to;
  size_t fromLength, toLength;
  long size, i;
  int count = 0;

  if (argc != 4)
    {
      fprintf(stderr, "usage: %s file from to\n", argv[0]);
      return 2;
    }
  from = argv[2];
  to = argv[3];
  fromLength = strlen(from) + 1;
  toLength = strlen(to);
  if (toLength >= fromLength)
    {
      fprintf(stderr, "%s: \"%s\" is longer than \"%s\"\n", argv[0], to, from);
      return 2;
    }
  f = fopen(argv[1], "r+b");
  if (f == NULL)
    {
      perror(argv[1]);
      return 1;
    }
  if (fseek(f, 0, SEEK_END) != 0 || (size = ftell(f)) < 0
      || fseek(f, 0, SEEK_SET) != 0)
    {
      perror(argv[1]);
      return 1;
    }
  data = malloc(size);
  if (data == NULL || fread(data, 1, size, f) != (size_t)size)
    {
      fprintf(stderr, "%s: cannot read\n", argv[1]);
      return 1;
    }
  for (i = 1; i + (long)fromLength <= size; i++)
    {
      if (data[i - 1] == '\0' && memcmp(data + i, from, fromLength) == 0)
        {
          memset(data + i, 0, fromLength);
          memcpy(data + i, to, toLength);
          if (fseek(f, i, SEEK_SET) != 0
              || fwrite(data + i, 1, fromLength, f) != fromLength)
            {
              perror(argv[1]);
              return 1;
            }
          count++;
        }
    }
  if (fclose(f) != 0)
    {
      perror(argv[1]);
      return 1;
    }
  free(data);
  printf("%d\n", count);
  return 0;
}
