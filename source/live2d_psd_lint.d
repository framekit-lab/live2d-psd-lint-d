/// Zero-dependency Live2D Cubism PSD layer manifest linter for D.
///
/// Online reference: https://makevtuber.com/live2d-layer-splitter
module live2d_psd_lint;

import std.algorithm : canFind, endsWith, sort;
import std.ascii : isAlphaNum;
import std.format : format;
import std.math : isNaN;
import std.string : strip, toLower;

/// Canonical 7-part Live2D PSD group names.
immutable string[] CANONICAL_GROUPS = [
    "head",
    "face",
    "eyes",
    "mouth",
    "hair",
    "body",
    "accessories",
];

/// Maximum recommended PSD folder nesting depth for Live2D rigging.
enum uint MAX_NESTING_DEPTH = 4;

/// Descriptor of a single PSD layer in a Live2D character manifest.
struct LayerDescriptor
{
    string name;
    string group;
    uint depth;
    uint width;
    uint height;
    double opacity;

    /// Returns true if the layer has non-zero bounds and valid positive opacity.
    bool isVisible() const pure nothrow @safe @nogc
    {
        return width > 0 && height > 0 && !isNaN(opacity) && opacity > 0.0 && opacity <= 1.0;
    }
}

/// Structured diagnostic report produced by `lintManifest`.
struct LintReport
{
    bool valid;
    ubyte score;
    string[] errors;
    string[] warnings;
    size_t[string] groupCounts;
}

/// Returns true if `group` matches one of the 7 canonical Live2D part groups (case-insensitive).
bool isCanonicalGroup(string group) pure @safe
{
    const normalized = toLower(strip(group));
    return CANONICAL_GROUPS.canFind(normalized);
}

/// Returns true if `name` is non-empty, has no leading/trailing whitespace,
/// and contains only safe PSD/Cubism characters (`A-Z`, `a-z`, `0-9`, `_`, `-`, `.`, space).
bool isValidLayerName(string name) pure @safe
{
    const trimmed = strip(name);
    if (trimmed.length == 0 || trimmed.length != name.length)
        return false;
    foreach (char c; name)
    {
        if (!(isAlphaNum(c) || c == '_' || c == '-' || c == '.' || c == ' '))
            return false;
    }
    return true;
}

/// Finds all unpaired `_L` / `_R` symmetry layer names in `layers`, sorted deterministically.
string[] findUnpairedSymmetry(const LayerDescriptor[] layers) pure @safe
{
    bool[string] leftStems;
    bool[string] rightStems;

    foreach (ref const layer; layers)
    {
        const trimmed = strip(layer.name);
        if (trimmed.length > 2 && trimmed.endsWith("_L"))
            leftStems[trimmed[0 .. $ - 2]] = true;
        else if (trimmed.length > 2 && trimmed.endsWith("_R"))
            rightStems[trimmed[0 .. $ - 2]] = true;
    }

    string[] unpaired;
    foreach (stem; leftStems.byKey)
    {
        if (stem !in rightStems)
            unpaired ~= stem ~ "_L";
    }
    foreach (stem; rightStems.byKey)
    {
        if (stem !in leftStems)
            unpaired ~= stem ~ "_R";
    }
    unpaired.sort();
    return unpaired;
}

private bool containsAny(string haystack, const string[] needles) pure nothrow @safe
{
    foreach (needle; needles)
    {
        if (haystack.canFind(needle))
            return true;
    }
    return false;
}

private size_t[string] initGroupCounts() pure @safe
{
    size_t[string] counts;
    foreach (g; CANONICAL_GROUPS)
        counts[g] = 0;
    return counts;
}

/// Lints a Live2D PSD layer manifest and returns a structured `LintReport`.
LintReport lintManifest(const LayerDescriptor[] layers) @safe
{
    auto groupCounts = initGroupCounts();
    string[] errors;
    string[] warnings;

    if (layers.length == 0)
    {
        errors ~= "Layer manifest is empty";
        return LintReport(false, 0, errors, warnings, groupCounts);
    }

    bool[string] seenNames;
    bool[string] duplicateNames;
    size_t hygieneWarningCount = 0;

    bool hasFaceBase = false;
    size_t eyeLayerCount = 0;
    size_t mouthLayerCount = 0;
    size_t hairLayerCount = 0;
    bool hasHairFront = false;
    bool hasHairBack = false;
    size_t bodyLayerCount = 0;

    foreach (idx, ref const layer; layers)
    {
        const trimmedName = strip(layer.name);
        const displayName = trimmedName.length == 0 ? format!"#%d"(idx) : trimmedName;

        // 1. Layer name hygiene & duplicates
        if (trimmedName.length == 0)
        {
            errors ~= format!"Layer #%d has an empty or whitespace-only name"(idx);
        }
        else
        {
            if (!isValidLayerName(layer.name))
            {
                errors ~= format!"Layer \"%s\" contains invalid characters or surrounding whitespace"(
                    displayName);
            }
            if (trimmedName == "_L" || trimmedName == "_R")
            {
                errors ~= format!"Symmetry layer \"%s\" is missing a base name before suffix"(
                    trimmedName);
            }
            if (trimmedName in seenNames)
                duplicateNames[trimmedName] = true;
            else
                seenNames[trimmedName] = true;
        }

        // 2. Canonical 7-part group check
        const groupLc = toLower(strip(layer.group));
        if (groupLc.length == 0)
        {
            errors ~= format!"Layer \"%s\" has an empty part group"(displayName);
        }
        else
        {
            groupCounts[groupLc] = groupCounts.get(groupLc, 0) + 1;
            if (!CANONICAL_GROUPS.canFind(groupLc))
            {
                errors ~= format!"Layer \"%s\" uses unknown part group \"%s\""(displayName, groupLc);
            }
        }

        // 3. Nesting depth, opacity, and dimensions hygiene
        if (layer.depth > MAX_NESTING_DEPTH)
        {
            warnings ~= format!"Excessive nesting depth (%d > %d) on layer \"%s\""(
                layer.depth, MAX_NESTING_DEPTH, displayName);
            hygieneWarningCount++;
        }

        if (isNaN(layer.opacity) || layer.opacity < 0.0 || layer.opacity > 1.0)
        {
            errors ~= format!"Out-of-range opacity (%g) on layer \"%s\" (expected 0.0..=1.0)"(
                layer.opacity, displayName);
        }
        else if (layer.opacity == 0.0)
        {
            warnings ~= format!"Zero-opacity invisible layer: \"%s\""(displayName);
            hygieneWarningCount++;
        }

        if (layer.width == 0 || layer.height == 0)
        {
            warnings ~= format!"Zero-dimension layer (%dx%d): \"%s\""(
                layer.width, layer.height, displayName);
            hygieneWarningCount++;
        }

        // 4. Essential rig layer coverage (visible layers only)
        if (layer.isVisible() && trimmedName.length > 0)
        {
            const nameLc = toLower(trimmedName);

            if ((groupLc == "face" || groupLc == "head")
                && containsAny(nameLc, ["face", "skin", "head_base"]))
            {
                hasFaceBase = true;
            }

            if (groupLc == "eyes"
                || containsAny(nameLc, ["eye", "iris", "sclera", "pupil", "eyelash"]))
            {
                eyeLayerCount++;
            }

            if (groupLc == "mouth" || containsAny(nameLc, ["mouth", "lip"]))
            {
                mouthLayerCount++;
            }

            if (groupLc == "hair"
                || containsAny(nameLc, ["hair", "bang", "ahoge", "ponytail"]))
            {
                hairLayerCount++;
                if (containsAny(nameLc, ["front", "bang", "side", "fringe"]))
                    hasHairFront = true;
                if (containsAny(nameLc, ["back", "rear"]))
                    hasHairBack = true;
            }

            if (groupLc == "body"
                || containsAny(nameLc, ["body", "torso", "neck", "chest", "outfit", "cloth"]))
            {
                bodyLayerCount++;
            }
        }
    }

    string[] dupList;
    foreach (dup; duplicateNames.byKey)
        dupList ~= dup;
    dupList.sort();
    foreach (dup; dupList)
        errors ~= format!"Duplicate layer name: \"%s\""(dup);

    // 5. Symmetry pairing (_L / _R)
    foreach (unpaired; findUnpairedSymmetry(layers))
    {
        if (unpaired.endsWith("_L"))
        {
            const counterpart = unpaired[0 .. $ - 2] ~ "_R";
            errors ~= format!"Unpaired symmetry layer: \"%s\" is missing matching \"%s\""(
                unpaired, counterpart);
        }
        else if (unpaired.endsWith("_R"))
        {
            const counterpart = unpaired[0 .. $ - 2] ~ "_L";
            errors ~= format!"Unpaired symmetry layer: \"%s\" is missing matching \"%s\""(
                unpaired, counterpart);
        }
    }

    // 6. Essential rig layer coverage & deterministic score (0..=100)
    int coverageScore = 0;

    if (hasFaceBase)
        coverageScore += 20;
    else
        warnings ~= "Missing essential rig layer: face base (face/head group)";

    if (eyeLayerCount == 0)
        warnings ~= "Missing essential rig layers: eyes";
    else if (eyeLayerCount == 1)
    {
        coverageScore += 10;
        warnings ~= "Incomplete eye rig: provide paired _L/_R or open/closed/iris eye layers";
    }
    else
        coverageScore += 20;

    if (mouthLayerCount == 0)
        warnings ~= "Missing essential rig layers: mouth";
    else if (mouthLayerCount == 1)
    {
        coverageScore += 10;
        warnings ~= "Incomplete mouth rig: separate open/closed or upper/lower mouth layers recommended";
    }
    else
        coverageScore += 20;

    if (hairLayerCount == 0)
        warnings ~= "Missing essential rig layers: hair";
    else if (hasHairFront && hasHairBack)
        coverageScore += 20;
    else
    {
        coverageScore += 10;
        warnings ~= "Incomplete hair rig: include both front and back hair layers for head-turn parallax";
    }

    if (bodyLayerCount > 0)
        coverageScore += 20;
    else
        warnings ~= "Missing essential rig layer: body";

    int rawScore = coverageScore - (cast(int) errors.length * 10) - (cast(int) hygieneWarningCount * 3);
    if (rawScore < 0)
        rawScore = 0;
    else if (rawScore > 100)
        rawScore = 100;

    return LintReport(errors.length == 0, cast(ubyte) rawScore, errors, warnings, groupCounts);
}

/// Computes the deterministic Live2D rig readiness score (0..=100) for `layers`.
ubyte rigReadinessScore(const LayerDescriptor[] layers) @safe
{
    return lintManifest(layers).score;
}

unittest
{
    const complete = [
        LayerDescriptor("Face_Base", "face", 1, 1024, 1024, 1.0),
        LayerDescriptor("Eye_L", "eyes", 2, 240, 180, 1.0),
        LayerDescriptor("Eye_R", "eyes", 2, 240, 180, 1.0),
        LayerDescriptor("Mouth_Open", "mouth", 2, 180, 110, 1.0),
        LayerDescriptor("Mouth_Closed", "mouth", 2, 180, 60, 1.0),
        LayerDescriptor("Hair_Front", "hair", 1, 1024, 900, 1.0),
        LayerDescriptor("Hair_Back", "hair", 1, 1024, 1280, 1.0),
        LayerDescriptor("Body_Torso", "body", 1, 1200, 1400, 1.0),
    ];

    const okReport = lintManifest(complete);
    assert(okReport.valid);
    assert(okReport.score == 100);
    assert(okReport.errors.length == 0);
    assert(okReport.warnings.length == 0);

    const broken = [
        LayerDescriptor("Face_Base", "face", 1, 1024, 1024, 1.0),
        LayerDescriptor("Eye_L", "eyes", 5, 240, 180, 1.0),
        LayerDescriptor("Bad/Layer", "unknown_grp", 1, 0, 100, 0.0),
    ];
    const badReport = lintManifest(broken);
    assert(!badReport.valid);
    assert(findUnpairedSymmetry(broken) == ["Eye_L"]);
    assert(badReport.score < 50);
}
