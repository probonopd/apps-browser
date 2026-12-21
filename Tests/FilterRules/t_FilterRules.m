/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../Source/FilterRules.m"

static FRRuleSet *rulesFor(NSString *list)
{
    FRRuleSet *set = [[[FRRuleSet alloc] init] autorelease];
    [set addFilterList:list];
    return set;
}

static NSDictionary *only(NSArray *rules)
{
    return [rules count] == 1 ? [rules objectAtIndex:0] : nil;
}

static id trig(NSDictionary *rule, NSString *key)
{
    return [[rule objectForKey:@"trigger"] objectForKey:key];
}

static NSString *act(NSDictionary *rule)
{
    return [[rule objectForKey:@"action"] objectForKey:@"type"];
}

static NSArray *A(NSString *first, ...)
{
    NSMutableArray *a = [NSMutableArray array];
    va_list ap;
    NSString *s;

    va_start(ap, first);
    for (s = first; s; s = va_arg(ap, NSString *)) {
        [a addObject:s];
    }
    va_end(ap);
    return a;
}

int main(void)
{
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    FRRuleSet *set;
    NSDictionary *r;
    NSArray *rules;

    PASS_EQUAL(FRURLFilterForPattern(@"||ads.example.com^"),
               @"^[^:]+:(//)?([^/]+\\.)?ads\\.example\\.com([^a-zA-Z0-9_.%-].*)?$",
               "a host anchor takes subdomains, a final separator may be the end");
    PASS_EQUAL(FRURLFilterForPattern(@"|https://a.com/x|"), @"^https://a\\.com/x$",
               "start and end anchors");
    PASS_EQUAL(FRURLFilterForPattern(@"/banner/*/img^ad"),
               @"/banner/.*/img[^a-zA-Z0-9_.%-]ad", "wildcards and a separator inside");
    PASS_EQUAL(FRURLFilterForPattern(@"/ads[0-9]+\\.js/"), @"ads[0-9]+\\.js",
               "a regular expression WebKit can read passes through");
    PASS(FRURLFilterForPattern(@"/\\d+ad/") == nil, "\\d is beyond WebKit");
    PASS(FRURLFilterForPattern(@"/(ad|banner)\\./") == nil, "so is alternation");
    PASS(FRURLFilterForPattern(@"/ad{2}/") == nil, "and counted repetition");
    PASS(FRURLFilterForPattern(@"||ä.de^") == nil, "non-ASCII patterns are left out");

    r = only([rulesFor(@"||ads.example.com^") networkRules]);
    PASS_EQUAL(act(r), @"block", "a network filter blocks");
    PASS(trig(r, @"resource-type") == nil, "with no type option, every type");

    rules = [rulesFor(@"@@||example.com^$xhr,3p\n||example.com^") networkRules];
    PASS([rules count] == 2 && [act([rules objectAtIndex:0]) isEqual:@"block"]
         && [act([rules objectAtIndex:1]) isEqual:@"ignore-previous-rules"],
         "exceptions come after the blocks they undo");
    r = [rules lastObject];
    PASS_EQUAL(trig(r, @"resource-type"), A(@"fetch", nil), "xhr is fetch");
    PASS_EQUAL(trig(r, @"load-type"), A(@"third-party", nil), "3p is third-party");

    r = only([rulesFor(@"||x.com^$script,domain=a.com|b.com") networkRules]);
    PASS_EQUAL(trig(r, @"if-domain"), A(@"*a.com", @"*b.com", nil), "domain= with subdomains");
    PASS_EQUAL(trig(r, @"resource-type"), A(@"script", nil), "script");
    r = only([rulesFor(@"||x.com^$from=~a.com") networkRules]);
    PASS_EQUAL(trig(r, @"unless-domain"), A(@"*a.com", nil), "from= excluding");
    set = rulesFor(@"||x.com^$domain=a.com|~b.a.com");
    PASS([[set networkRules] count] == 0 && [set skippedCount] == 1,
         "included and excluded domains at once are beyond WebKit");

    set = rulesFor(@"*$script,1p,domain=~kat.ai|kat.*|katbay.*\n||y.com^$domain=~google.*\n"
                   @"kat.*##.ad\n~google.*##.side");
    PASS([[set networkRules] count] == 0 && [[set cosmeticRules] count] == 0 && [set skippedCount] == 4,
         "sites WebKit cannot name (kat.*) are never dropped in a way that widens the filter");
    r = only([rulesFor(@"||x.com^$domain=a.com|b.*") networkRules]);
    PASS_EQUAL(trig(r, @"if-domain"), A(@"*a.com", nil), "dropping one of several included sites narrows it");

    r = only([rulesFor(@"||x.com^$~script,~image") networkRules]);
    PASS([trig(r, @"resource-type") containsObject:@"style-sheet"]
         && ![trig(r, @"resource-type") containsObject:@"script"]
         && ![trig(r, @"resource-type") containsObject:@"image"], "negated types");
    r = only([rulesFor(@"*$image,to=ads.com") networkRules]);
    PASS_EQUAL(trig(r, @"url-filter"), FRURLFilterForPattern(@"||ads.com^"), "to= names the host");
    r = only([rulesFor(@"||x.com/a.js$frame,1p,match-case,important") networkRules]);
    PASS_EQUAL(trig(r, @"resource-type"), A(@"child-document", nil), "frame");
    PASS_EQUAL(trig(r, @"load-type"), A(@"first-party", nil), "1p");
    PASS_EQUAL(trig(r, @"url-filter-is-case-sensitive"), [NSNumber numberWithBool:YES], "match-case");
    PASS(only([rulesFor(@"||x.com/a.js$script,redirect=noopjs") networkRules]) != nil,
         "redirect= still blocks");

    set = rulesFor(@"||x.com^$removeparam=utm\n||y.com^$csp=script-src 'none'\n"
                   @"||z.com^$redirect-rule=noopjs\n||w.com^$frobnicate");
    PASS([[set networkRules] count] == 0 && [set skippedCount] == 4,
         "options that rewrite or are unknown leave the filter out");

    set = [[[FRRuleSet alloc] init] autorelease];
    [set addFilterList:@"||ads.com^$script\n||keep.com^"];
    [set addFilterList:@"||ads.com^$script,badfilter"];
    r = only([set networkRules]);
    PASS([trig(r, @"url-filter") isEqual:FRURLFilterForPattern(@"||keep.com^")],
         "badfilter in one list cancels the filter of another");

    rules = [rulesFor(@"# hosts\n0.0.0.0 tracker.example\n127.0.0.1 localhost\n"
                      @"plain.example.org\n::1 ip6-localhost") networkRules];
    PASS([rules count] == 2
         && [trig([rules objectAtIndex:0], @"url-filter") isEqual:FRURLFilterForPattern(@"||tracker.example^")]
         && [trig([rules objectAtIndex:1], @"url-filter") isEqual:FRURLFilterForPattern(@"||plain.example.org^")],
         "hosts files and plain hostnames block those hosts");

    rules = [rulesFor(@"!#if env_firefox\n||ff.com^\n!#else\n||other.com^\n!#endif\n"
                      @"!#if !ext_ubol\n||ubo.com^\n!#if cap_html_filtering\n||html.com^\n!#endif\n!#endif\n"
                      @"!#if (ext_ublock || adguard) && !env_mobile\n||both.com^\n!#endif") networkRules];
    PASS([rules count] == 3
         && [trig([rules objectAtIndex:0], @"url-filter") isEqual:FRURLFilterForPattern(@"||other.com^")]
         && [trig([rules objectAtIndex:1], @"url-filter") isEqual:FRURLFilterForPattern(@"||ubo.com^")]
         && [trig([rules objectAtIndex:2], @"url-filter") isEqual:FRURLFilterForPattern(@"||both.com^")],
         "!#if, !#else, nesting and expressions as in uBlock Origin");

    rules = [rulesFor(@"##.ad\n##.banner\nexample.com#@#.ad\n#@#.banner\n"
                      @"news.com,shop.com##.promo\nshop.com#@#.promo\n~blog.com##.side") cosmeticRules];
    PASS([rules count] == 3, "generic, specific and excluded hiding");
    r = [rules objectAtIndex:0];
    PASS([[[r objectForKey:@"action"] objectForKey:@"selector"] isEqual:@".ad"]
         && [trig(r, @"unless-domain") isEqual:A(@"*example.com", nil)],
         "a site exception keeps a generic selector off that site");
    r = [rules objectAtIndex:1];
    PASS([trig(r, @"if-domain") isEqual:A(@"*news.com", nil)], "a site exception narrows specific hiding");
    r = [rules objectAtIndex:2];
    PASS([trig(r, @"unless-domain") isEqual:A(@"*blog.com", nil)], "hiding everywhere but a site");

    set = rulesFor(@"example.com##+js(set, a, 1)\n##div:has-text(Ad)\nexample.com##^script\n"
                   @"example.com#?#div:-abp-has(.x)\n##div:has(> .sponsored)");
    rules = [set cosmeticRules];
    PASS([rules count] == 1 && [[[[rules objectAtIndex:0] objectForKey:@"action"] objectForKey:@"selector"]
                                isEqual:@"div:has(> .sponsored)"],
         "scriptlets, HTML and procedural filters are left out, :has() stays");

    set = rulesFor(@"@@||site.com^$document\n@@||game.com^$generichide\n##.ad\n||ads.com^");
    rules = [set networkRules];
    PASS([act([rules lastObject]) isEqual:@"ignore-previous-rules"]
         && [trig([rules lastObject], @"if-top-url") isEqual:A(FRURLFilterForPattern(@"||site.com^"), nil)],
         "$document ends blocking on a site");
    rules = [set cosmeticRules];
    PASS([rules count] == 3 && [act([rules objectAtIndex:1]) isEqual:@"ignore-previous-rules"]
         && [act([rules objectAtIndex:2]) isEqual:@"ignore-previous-rules"],
         "$generichide and $document end hiding on a site");

    rules = [rulesFor(@"@@||ads.com/gpt.js$script,domain=news.com\n||ads.com^$script,important,domain=news.com\n"
                      @"||other.com^\n@@||news.com^$document") networkRules];
    PASS([rules count] == 4
         && [act([rules objectAtIndex:0]) isEqual:@"block"]
         && [trig([rules objectAtIndex:0], @"url-filter") isEqual:FRURLFilterForPattern(@"||other.com^")]
         && [act([rules objectAtIndex:1]) isEqual:@"ignore-previous-rules"]
         && [act([rules objectAtIndex:2]) isEqual:@"block"]
         && [trig([rules objectAtIndex:2], @"url-filter") isEqual:FRURLFilterForPattern(@"||ads.com^")]
         && trig([rules objectAtIndex:3], @"if-top-url") != nil,
         "$important blocks come after the exceptions they override, before $document");

    PASS_EQUAL(FRScriptletArguments(@"set, ads.on, false"), A(@"set", @"ads.on", @"false", nil),
               "scriptlet arguments split on commas and are trimmed");
    PASS_EQUAL(FRScriptletArguments(@"rpnt, script, '/a,b/', 'x'"), A(@"rpnt", @"script", @"/a,b/", @"x", nil),
               "quoted arguments keep their commas and lose their quotes");
    PASS_EQUAL(FRScriptletArguments(@"aopr, a\\,b"), A(@"aopr", @"a,b", nil), "an escaped comma is a comma");

    set = [[[FRRuleSet alloc] init] autorelease];
    [set addFilterList:@"youtube.com##+js(json-prune, adPlacements)\n"
                       @"kat.*##+js(nowoif)\n"
                       @"news.com,~shop.news.com##+js(aopr, ads)\n"
                       @"site.org##+js(trusted-click-element, button.reject)\n"
                       @"foo.org##+js(set, a, 1)\nfoo.org#@#+js(set, a, 1)\nbar.org##+js(set, b, 1)\nbar.org#@#+js()"
               trusted:NO];
    [set addFilterList:@"site.org##+js(trusted-click-element, button.ok)" trusted:YES];
    {
        NSDictionary *table = [set scriptletTable];

        PASS_EQUAL(FRScriptletCallsForHost(table, @"www.youtube.com"),
                   [NSArray arrayWithObject:A(@"json-prune", @"adPlacements", nil)],
                   "a site's scriptlets apply to its subdomains");
        PASS_EQUAL(FRScriptletCallsForHost(table, @"kat.am"), [NSArray arrayWithObject:A(@"nowoif", nil)],
                   "an entity (kat.*) matches any ending");
        PASS([FRScriptletCallsForHost(table, @"news.com") count] == 1
             && [FRScriptletCallsForHost(table, @"shop.news.com") count] == 0,
             "an excluded subdomain gets none");
        PASS_EQUAL(FRScriptletCallsForHost(table, @"site.org"),
                   [NSArray arrayWithObject:A(@"trusted-click-element", @"button.ok", nil)],
                   "trusted scriptlets only from trusted lists");
        PASS([FRScriptletCallsForHost(table, @"foo.org") count] == 0, "an exception removes a call");
        PASS([FRScriptletCallsForHost(table, @"bar.org") count] == 0, "#@#+js() removes them all");
        PASS([FRScriptletCallsForHost(table, @"other.net") count] == 0, "other sites get none");
    }

    set = rulesFor(@"127.0.0.1##.banner\n127.0.0.1##a[href$=\".exe\"]");
    PASS([[set networkRules] count] == 0 && [[set cosmeticRules] count] == 2,
         "a filter for an address is no hosts file line");

    set = rulesFor(@"127.0.0.1##+js(set, a, 1)\n127.0.0.1##.banner");
    PASS([[set networkRules] count] == 0 && [[set cosmeticRules] count] == 1
         && [FRScriptletCallsForHost([set scriptletTable], @"127.0.0.1") count] == 1,
         "scriptlets for an address are kept as such");

    set = [[[FRRuleSet alloc] init] autorelease];
    [set addFilterList:@"||ads.com^\n##.ad\n||big.com^$important" trusted:NO identifier:@"one"];
    [set addFilterList:@"@@||ads.com^$domain=news.com\n||track.com^\n##.promo\n#@#.ad" trusted:NO identifier:@"two"];
    rules = [set networkRulesForList:@"one"];
    PASS([rules count] == 3
         && [trig([rules objectAtIndex:0], @"url-filter") isEqual:FRURLFilterForPattern(@"||ads.com^")]
         && [act([rules objectAtIndex:1]) isEqual:@"ignore-previous-rules"]
         && [trig([rules objectAtIndex:2], @"url-filter") isEqual:FRURLFilterForPattern(@"||big.com^")],
         "a list's own blocks, every list's exceptions, then its own $important blocks");
    rules = [set networkRulesForList:@"two"];
    PASS([rules count] == 2 && [trig([rules objectAtIndex:0], @"url-filter")
                                 isEqual:FRURLFilterForPattern(@"||track.com^")],
         "the other list's blocks stay with it");
    PASS([[set cosmeticRulesForList:@"one"] count] == 0
         && [[set cosmeticRulesForList:@"two"] count] == 1,
         "hiding goes with its list, and an exception from another list still applies");
    {
        FRRuleSet *other = [[[FRRuleSet alloc] init] autorelease];
        [other addFilterList:@"||ads.com^\n##.ad\n||big.com^$important" trusted:NO identifier:@"one"];
        [other addFilterList:@"||track.com^\n##.promo" trusted:NO identifier:@"two"];
        PASS(![[set exceptionsSignature] isEqual:[other exceptionsSignature]]
             && [[set exceptionsSignature] isEqual:[set exceptionsSignature]],
             "the exceptions' signature changes with them");
    }

    PASS(only([rulesFor(@"||x.com/#hash") networkRules]) != nil, "a # in a URL pattern is no cosmetic filter");
    PASS(only([rulesFor(@"##a[href$=\".exe\"]") cosmeticRules]) != nil, "a $ in a selector is no option");

    [pool release];
    return 0;
}
