//  FlutterAndroidTemplate.swift
//  TaskHarborCore
//
//  内置 Flutter Android 工作流模板（构建 AAB 并登记制品）

import Foundation

public enum FlutterAndroidTemplate {
    // 生成一个可直接执行的 WorkflowSpec
    // 参数说明：
    // - repoDir: 源码目录名（相对工作目录），默认 "repo"
    // - flutterTarURL: Flutter SDK 压缩包下载地址（Linux x64）
    // - aabPath: 产物路径（相对于工作目录），默认 "repo/build/app/outputs/bundle/release/app-release.aab"
    // - extraEnv: 附加的环境变量（在各步骤合并注入）
    public static func makeWorkflow(
        name: String = "flutter-android-build",
        repoDir: String = "repo",
        flutterTarURL: String = "https://storage.googleapis.com/flutter_infra_release/releases/stable/linux/flutter_linux_3.22.2-stable.tar.xz",
        aabPath: String = "repo/build/app/outputs/bundle/release/app-release.aab",
        extraEnv: [String:String] = [:]
    ) -> WorkflowSpec {
        // common PATH export 片段
        let exportPATH = """
        export PATH="$PWD/flutter/bin:$PATH"
        """
        // 步骤定义
        let steps: [WorkflowSpec.Job.Step] = [
            .init(
                name: "Setup Flutter",
                run: """
                curl -s \(flutterTarURL) -o flutter.tar.xz
                tar xf flutter.tar.xz
                \(exportPATH)
                flutter --version
                """,
                uses: nil,
                env: extraEnv,
                timeoutSeconds: 600,
                artifacts: nil
            ),
            .init(
                name: "Flutter pub get",
                run: """
                \(exportPATH)
                cd \(repoDir)
                flutter pub get
                """,
                uses: nil,
                env: extraEnv,
                timeoutSeconds: 600,
                artifacts: nil
            ),
            .init(
                name: "Build AAB",
                run: """
                \(exportPATH)
                cd \(repoDir)
                flutter build appbundle --release
                """,
                uses: nil,
                env: extraEnv,
                timeoutSeconds: 1800,
                artifacts: [
                    .init(path: aabPath, name: "app-release.aab", contentType: "application/octet-stream")
                ]
            )
        ]

        // 单 Job 工作流
        let job = WorkflowSpec.Job(
            name: "build-android",
            needs: nil,
            steps: steps,
            // 可根据需要在这里提供默认 ANDROID_HOME 等环境变量
            // "ANDROID_HOME": "/opt/android/sdk"
            env: [:],
            timeoutSeconds: 3600
        )

        return WorkflowSpec(
            name: name,
            jobs: ["build-android": job],
            env: [:]
        )
    }
}
