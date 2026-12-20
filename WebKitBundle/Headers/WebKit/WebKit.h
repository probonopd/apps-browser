/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* The WebKit.h of the framework that is built into WebKitBundle/stage.
 * Build.app looks for the headers a project includes before it starts make,
 * and treats one whose file name exists in the project as the project's own;
 * without this file it would ask for a WebKit.framework to be installed in
 * the system, which this build does not need. */
#import "../../stage/System/Library/Headers/WebKit/WebKit.h"
