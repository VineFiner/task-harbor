//  TemplatesRegistry.swift
//  TaskHarborCore
//
//  模板注册表：统一对外暴露内置工作流模板构造器

import Foundation

public enum TemplatesRegistry {
    public enum TemplateKey: String {
        case flutterAndroid = "flutter-android"
    }

    // 获取模板对应的 WorkflowSpec 构造器
    // 可扩展更多模板（iOS、Generic 等）
    public static func make(_ key: TemplateKey, options: [String:String] = [:]) -> WorkflowSpec {
        switch key {
        case .flutterAndroid:
            let name = options["name"] ?? "flutter-android-build"
            let repoDir = options["repoDir"] ?? "repo"
            let tarURL = options["flutterTarURL"] ?? "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.22.2-stable.tar.xz"
            let aabPath = options["aabPath"] ?? "repo/build/app/outputs/bundle/release/app-release.aab"
            // 透传所有额外环境变量（以 env: 前缀开头）
            var extraEnv: [String:String] = [:]
            for (k, v) in options where k.hasPrefix("env:") {
                let key = String(k.dropFirst(4))
                extraEnv[key] = v
            }
            return FlutterAndroidTemplate.makeWorkflow(
                name: name,
                repoDir: repoDir,
                flutterTarURL: tarURL,
                aabPath: aabPath,
                extraEnv: extraEnv
            )
        }
    }
}