#!/usr/bin/env python3
"""Add a WidgetKit app-extension target (PrayerAlarmWidget) to the Runner project.

The extension's only job is drawing the AlarmKit countdown / paused Live
Activity (snooze) on the Lock Screen and in the Dynamic Island. Without it
the system may drop alarms.

Creates:
- ios/PrayerAlarmWidget group with PrayerAlarmWidgetBundle.swift +
  AlarmKitMetadata.swift + AlarmLiveActivity.swift + Info.plist
- PBXNativeTarget "PrayerAlarmWidget" (app extension, bundle id
  com.yousef.prayer-alarm.PrayerAlarmWidget) with Sources/Frameworks/
  Resources phases
- "Embed App Extensions" copy phase in the Runner target + target dependency
- "-weak_framework AlarmKit" in OTHER_LDFLAGS of the extension AND of the
  Runner (Runner's StopPrayerAlarmsIntent.swift imports AlarmKit directly;
  weak linking keeps the app launching on iOS < 26).

Run from anywhere; operates on the project in place. Exits early if a
target named PrayerAlarmWidget already exists.
"""
import sys

sys.path.insert(0, "/home/hatch/.local/lib/python3.12/site-packages")

from pbxproj import XcodeProject
from pbxproj.pbxsections import (
    PBXBuildFile,
    PBXContainerItemProxy,
    PBXCopyFilesBuildPhase,
    PBXFileReference,
    PBXFrameworksBuildPhase,
    PBXGroup,
    PBXNativeTarget,
    PBXResourcesBuildPhase,
    PBXSourcesBuildPhase,
    PBXTargetDependency,
    XCBuildConfiguration,
    XCConfigurationList,
)

PROJECT = "/home/hatch/workspace/prayer-alarm-app/ios/Runner.xcodeproj/project.pbxproj"
WIDGET_BUNDLE_ID = "com.yousef.prayer-alarm.PrayerAlarmWidget"


def new(cls, fields):
    obj = cls().parse({"_id": cls._generate_id(), **fields})
    return obj


def add(project, obj):
    project.objects[obj.get_id()] = obj
    return obj


def main():
    project = XcodeProject.load(PROJECT)
    if project.get_target_by_name("PrayerAlarmWidget") is not None:
        print("PrayerAlarmWidget target already exists; nothing to do.")
        return

    runner = project.get_target_by_name("Runner")
    assert runner is not None
    project_obj = project.objects[project.rootObject]
    main_group = project.objects[project_obj.mainGroup]
    products_group = project.objects[project_obj.productRefGroup]

    # ---------- file references ----------
    def swift_ref_for(name):
        return new(
            PBXFileReference,
            {
                "isa": "PBXFileReference",
                "fileEncoding": 4,
                "lastKnownFileType": "sourcecode.swift",
                "path": name,
                "sourceTree": "<group>",
            },
        )

    bundle_ref = swift_ref_for("PrayerAlarmWidgetBundle.swift")
    metadata_ref = swift_ref_for("AlarmKitMetadata.swift")
    activity_ref = swift_ref_for("AlarmLiveActivity.swift")
    plist_ref = new(
        PBXFileReference,
        {
            "isa": "PBXFileReference",
            "lastKnownFileType": "text.plist.xml",
            "path": "Info.plist",
            "sourceTree": "<group>",
        },
    )
    appex_ref = new(
        PBXFileReference,
        {
            "isa": "PBXFileReference",
            "explicitFileType": "wrapper.app-extension",
            "includeInIndex": 0,
            "path": "PrayerAlarmWidget.appex",
            "sourceTree": "BUILT_PRODUCTS_DIR",
        },
    )
    widgetkit_ref = new(
        PBXFileReference,
        {
            "isa": "PBXFileReference",
            "lastKnownFileType": "wrapper.framework",
            "name": "WidgetKit.framework",
            "path": "System/Library/Frameworks/WidgetKit.framework",
            "sourceTree": "SDKROOT",
        },
    )
    swiftui_ref = new(
        PBXFileReference,
        {
            "isa": "PBXFileReference",
            "lastKnownFileType": "wrapper.framework",
            "name": "SwiftUI.framework",
            "path": "System/Library/Frameworks/SwiftUI.framework",
            "sourceTree": "SDKROOT",
        },
    )
    for ref in (
        bundle_ref,
        metadata_ref,
        activity_ref,
        plist_ref,
        appex_ref,
        widgetkit_ref,
        swiftui_ref,
    ):
        add(project, ref)

    # ---------- groups ----------
    widget_group = new(
        PBXGroup,
        {
            "isa": "PBXGroup",
            "children": [
                bundle_ref.get_id(),
                metadata_ref.get_id(),
                activity_ref.get_id(),
                plist_ref.get_id(),
            ],
            "path": "PrayerAlarmWidget",
            "sourceTree": "<group>",
        },
    )
    add(project, widget_group)
    main_group.children.append(widget_group.get_id())
    products_group.children.append(appex_ref.get_id())

    # ---------- build files ----------
    bundle_build = add(project, PBXBuildFile.create(bundle_ref))
    metadata_build = add(project, PBXBuildFile.create(metadata_ref))
    activity_build = add(project, PBXBuildFile.create(activity_ref))
    widgetkit_build = add(project, PBXBuildFile.create(widgetkit_ref))
    swiftui_build = add(project, PBXBuildFile.create(swiftui_ref))
    appex_build = add(project, PBXBuildFile.create(appex_ref))

    # ---------- widget build phases ----------
    sources_phase = new(
        PBXSourcesBuildPhase,
        {
            "isa": "PBXSourcesBuildPhase",
            "buildActionMask": 2147483647,
            "files": [
                bundle_build.get_id(),
                metadata_build.get_id(),
                activity_build.get_id(),
            ],
            "runOnlyForDeploymentPostprocessing": 0,
        },
    )
    frameworks_phase = new(
        PBXFrameworksBuildPhase,
        {
            "isa": "PBXFrameworksBuildPhase",
            "buildActionMask": 2147483647,
            "files": [widgetkit_build.get_id(), swiftui_build.get_id()],
            "runOnlyForDeploymentPostprocessing": 0,
        },
    )
    resources_phase = new(
        PBXResourcesBuildPhase,
        {
            "isa": "PBXResourcesBuildPhase",
            "buildActionMask": 2147483647,
            "files": [],
            "runOnlyForDeploymentPostprocessing": 0,
        },
    )
    for phase in (sources_phase, frameworks_phase, resources_phase):
        add(project, phase)

    # ---------- widget build configurations ----------
    def widget_settings(extra):
        base = {
            "APPLICATION_EXTENSION_API_ONLY": "YES",
            "CLANG_ENABLE_MODULES": "YES",
            "CURRENT_PROJECT_VERSION": 1,
            "INFOPLIST_FILE": "PrayerAlarmWidget/Info.plist",
            "IPHONEOS_DEPLOYMENT_TARGET": "15.0",
            "LD_RUNPATH_SEARCH_PATHS": [
                "$(inherited)",
                "@executable_path/Frameworks",
                "@executable_path/../../Frameworks",
            ],
            "MARKETING_VERSION": "1.0",
            # AlarmKit exists only on iOS 26+; weak-link so the extension
            # still loads on older iOS (its content is @available-gated).
            "OTHER_LDFLAGS": ["$(inherited)", "-weak_framework", "AlarmKit"],
            "PRODUCT_BUNDLE_IDENTIFIER": WIDGET_BUNDLE_ID,
            "PRODUCT_NAME": "$(TARGET_NAME)",
            "SDKROOT": "iphoneos",
            "SKIP_INSTALL": "YES",
            "SWIFT_VERSION": "5.0",
            "TARGETED_DEVICE_FAMILY": "1,2",
        }
        base.update(extra)
        return base

    debug_cfg = new(
        XCBuildConfiguration,
        {
            "isa": "XCBuildConfiguration",
            "buildSettings": widget_settings(
                {
                    "DEBUG_INFORMATION_FORMAT": "dwarf",
                    "MTL_ENABLE_DEBUG_INFO": "YES",
                    "ONLY_ACTIVE_ARCH": "YES",
                    "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
                    "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
                },
            ),
            "name": "Debug",
        },
    )
    release_cfg = new(
        XCBuildConfiguration,
        {
            "isa": "XCBuildConfiguration",
            "buildSettings": widget_settings(
                {
                    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                    "MTL_ENABLE_DEBUG_INFO": "NO",
                    "SWIFT_COMPILATION_MODE": "wholemodule",
                    "SWIFT_OPTIMIZATION_LEVEL": "-O",
                },
            ),
            "name": "Release",
        },
    )
    profile_cfg = new(
        XCBuildConfiguration,
        {
            "isa": "XCBuildConfiguration",
            "buildSettings": widget_settings(
                {
                    "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
                    "MTL_ENABLE_DEBUG_INFO": "NO",
                    "SWIFT_COMPILATION_MODE": "wholemodule",
                    "SWIFT_OPTIMIZATION_LEVEL": "-O",
                },
            ),
            "name": "Profile",
        },
    )
    for cfg in (debug_cfg, release_cfg, profile_cfg):
        add(project, cfg)
    widget_cfg_list = new(
        XCConfigurationList,
        {
            "isa": "XCConfigurationList",
            "buildConfigurations": [
                debug_cfg.get_id(),
                release_cfg.get_id(),
                profile_cfg.get_id(),
            ],
            "defaultConfigurationIsVisible": 0,
            "defaultConfigurationName": "Release",
        },
    )
    add(project, widget_cfg_list)

    # ---------- widget target ----------
    widget_target = new(
        PBXNativeTarget,
        {
            "isa": "PBXNativeTarget",
            "buildConfigurationList": widget_cfg_list.get_id(),
            "buildPhases": [
                sources_phase.get_id(),
                frameworks_phase.get_id(),
                resources_phase.get_id(),
            ],
            "buildRules": [],
            "dependencies": [],
            "name": "PrayerAlarmWidget",
            "productName": "PrayerAlarmWidget",
            "productReference": appex_ref.get_id(),
            "productType": "com.apple.product-type.app-extension",
        },
    )
    add(project, widget_target)

    # ---------- Runner depends on the widget + embeds it ----------
    proxy = new(
        PBXContainerItemProxy,
        {
            "isa": "PBXContainerItemProxy",
            "containerPortal": project_obj.get_id(),
            "proxyType": 1,
            "remoteGlobalIDString": widget_target.get_id(),
            "remoteInfo": "PrayerAlarmWidget",
        },
    )
    add(project, proxy)
    dependency = new(
        PBXTargetDependency,
        {
            "isa": "PBXTargetDependency",
            "target": widget_target.get_id(),
            "targetProxy": proxy.get_id(),
        },
    )
    add(project, dependency)
    runner.dependencies.append(dependency.get_id())

    embed_phase = new(
        PBXCopyFilesBuildPhase,
        {
            "isa": "PBXCopyFilesBuildPhase",
            "buildActionMask": 2147483647,
            "dstPath": "",
            "dstSubfolderSpec": 13,
            "files": [appex_build.get_id()],
            "name": "Embed App Extensions",
            "runOnlyForDeploymentPostprocessing": 0,
        },
    )
    add(project, embed_phase)
    # Insert the embed phase right after "Embed Frameworks" in Runner.
    phases = list(runner.buildPhases)
    insert_at = len(phases)
    for i, phase_id in enumerate(phases):
        phase = project.objects[phase_id]
        if getattr(phase, "name", None) == "Embed Frameworks":
            insert_at = i + 1
            break
    phases.insert(insert_at, embed_phase.get_id())
    runner.buildPhases = phases

    # ---------- project targets ----------
    project_obj.targets.append(widget_target.get_id())
    # NOTE: do NOT write a TargetAttributes entry for the widget here — the
    # pbxproj library serialises a plain dict as a Python repr string, which
    # corrupts the file for Xcode. Xcode adds the attribute itself on open.

    # ---------- weak-link AlarmKit in the Runner target ----------
    # Runner's StopPrayerAlarmsIntent.swift imports AlarmKit directly.
    # Weak linking keeps the app launching on iOS < 26, where the
    # framework does not exist (all uses are @available-gated).
    runner_cfg_list = project.objects[runner.buildConfigurationList]
    for cfg_id in runner_cfg_list.buildConfigurations:
        cfg = project.objects[cfg_id]
        cfg.buildSettings["OTHER_LDFLAGS"] = [
            "$(inherited)",
            "-weak_framework",
            "AlarmKit",
        ]

    project.save()
    print(
        "PrayerAlarmWidget target added. Targets now:",
        [t.name for t in project.objects.get_targets()],
    )


if __name__ == "__main__":
    main()
