use std::path::PathBuf;
use tokio::process::Command;

#[cfg(windows)]
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

fn resolve_perfalyzer_bin() -> Result<PathBuf, String> {
    let exe_name = if cfg!(windows) { "perfalyzer.exe" } else { "perfalyzer" };

    // 1. Explicit environment override
    if let Ok(env_bin) = std::env::var("PERFALYZER_BIN") {
        let p = PathBuf::from(env_bin);
        if p.exists() {
            return Ok(p);
        }
    }

    // 2. Relative to current Tauri executable (packaged or target/debug)
    if let Ok(cur) = std::env::current_exe() {
        if let Some(dir) = cur.parent() {
            let candidates = [
                dir.join(exe_name),
                dir.join("bin").join(exe_name),
                dir.join("resources").join("bin").join(exe_name),
                dir.join("..").join("Resources").join("bin").join(exe_name),
                dir.join("..").join("lib").join("Perfalyzer").join("bin").join(exe_name),
                dir.join("..").join("..").join("..").join("..").join("bin").join(exe_name),
                dir.join("..").join("..").join("..").join("..").join("..").join("bin").join(exe_name),
            ];
            for c in candidates {
                if c.exists() {
                    return Ok(c);
                }
            }
        }
    }

    // 3. Relative to current working directory (e.g. apps/desktop during `tauri dev`)
    if let Ok(cwd) = std::env::current_dir() {
        let candidates = [
            cwd.join("bin").join(exe_name),
            cwd.join("..").join("..").join("bin").join(exe_name),
            cwd.join("..").join("..").join("..").join("bin").join(exe_name),
        ];
        for c in candidates {
            if c.exists() {
                return Ok(c);
            }
        }
    }

    // 4. Fallback to PATH
    Ok(PathBuf::from(exe_name))
}

async fn run_cli(args: &[String]) -> Result<String, String> {
    let bin = resolve_perfalyzer_bin()?;
    let mut cmd = Command::new(&bin);
    cmd.args(args);

    #[cfg(windows)]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }

    let output = cmd
        .output()
        .await
        .map_err(|e| format!("Failed to launch perfalyzer ({}): {}", bin.display(), e))?;

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
        let stdout = String::from_utf8_lossy(&output.stdout).trim().to_string();
        let detail = if !stderr.is_empty() { stderr } else { stdout };
        return Err(format!("perfalyzer failed: {}", detail));
    }

    String::from_utf8(output.stdout).map_err(|e| format!("Invalid UTF-8 from perfalyzer: {}", e))
}

#[tauri::command]
async fn check_environment() -> Result<serde_json::Value, String> {
    let out = run_cli(&["doctor".into(), "--json".into()]).await?;
    serde_json::from_str(&out).map_err(|e| format!("Invalid doctor JSON: {}", e))
}

#[tauri::command]
async fn analyze_video(
    path: String,
    target_game_fps: Option<f64>,
    dup_mad: Option<f64>,
    motion_mad: Option<f64>,
    pts_only: Option<bool>,
) -> Result<serde_json::Value, String> {
    let mut args = vec!["analyze".to_string(), path, "--json".to_string()];
    if let Some(fps) = target_game_fps {
        if fps > 0.0 {
            args.push("--fps-game".to_string());
            args.push(format!("{:.0}", fps));
        }
    }
    if let Some(dm) = dup_mad {
        args.push("--dup-mad".to_string());
        args.push(format!("{:.3}", dm));
    }
    if let Some(mm) = motion_mad {
        args.push("--motion-mad".to_string());
        args.push(format!("{:.3}", mm));
    }
    if pts_only.unwrap_or(false) {
        args.push("--pts-only".to_string());
    }

    let out = run_cli(&args).await?;
    serde_json::from_str(&out).map_err(|e| format!("Invalid analyze JSON: {}", e))
}

#[tauri::command]
async fn export_video_markdown(
    path: String,
    target_game_fps: Option<f64>,
) -> Result<String, String> {
    let mut args = vec!["analyze".to_string(), path, "--markdown".to_string()];
    if let Some(fps) = target_game_fps {
        if fps > 0.0 {
            args.push("--fps-game".to_string());
            args.push(format!("{:.0}", fps));
        }
    }
    run_cli(&args).await
}

#[tauri::command]
async fn analyze_presentmon(
    csv_path: String,
    compare_path: Option<String>,
) -> Result<serde_json::Value, String> {
    let mut args = vec!["presentmon".to_string(), csv_path, "--json".to_string()];
    if let Some(cmp) = compare_path {
        if !cmp.trim().is_empty() {
            args.push("--compare".to_string());
            args.push(cmp);
        }
    }
    let out = run_cli(&args).await?;
    serde_json::from_str(&out).map_err(|e| format!("Invalid presentmon JSON: {}", e))
}

#[tauri::command]
async fn run_diagnostics() -> Result<serde_json::Value, String> {
    let out = run_cli(&["diagnose".into(), "--json".into()]).await?;
    serde_json::from_str(&out).map_err(|e| format!("Invalid diagnose JSON: {}", e))
}

#[tauri::command]
async fn write_text_file(path: String, content: String) -> Result<(), String> {
    tokio::fs::write(&path, content)
        .await
        .map_err(|e| format!("Failed to write {}: {}", path, e))
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .setup(|app| {
            app_essentials::tauri_commands::setup_app_essentials(
                app.handle(),
                app_essentials::AppEssentialsConfig {
                    app_id: "perfalyzer".to_string(),
                    app_name: "Perfalyzer".to_string(),
                    version: env!("CARGO_PKG_VERSION").to_string(),
                    build_id: option_env!("PERFALYZER_BUILD_ID").map(str::to_string),
                    commit_sha: option_env!("PERFALYZER_COMMIT_SHA").map(str::to_string),
                    repo_slug: "Desktop-Tooling/perfalyzer".to_string(),
                    feed_url: None,
                    toolkit: "Tauri v2 / SolidJS".to_string(),
                    winget_id: Some("DesktopTooling.Perfalyzer".to_string()),
                    ms_store_url: None,
                    homebrew_cask: None,
                    logs_dir: None,
                    config_dir: None,
                    data_dir: None,
                    executable_path: None,
                    daemon_status_provider: None,
                    extra_fields_provider: None,
                    on_before_apply_update: None,
                    on_request_quit: None,
                    quiet_installer_args: vec![],
                    relaunch_after_install: true,
                },
            );
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            check_environment,
            analyze_video,
            export_video_markdown,
            analyze_presentmon,
            run_diagnostics,
            write_text_file,
            app_essentials::tauri_commands::app_essentials_get_snapshot,
            app_essentials::tauri_commands::app_essentials_check_for_updates,
            app_essentials::tauri_commands::app_essentials_install_update,
            app_essentials::tauri_commands::app_essentials_set_auto_check,
            app_essentials::tauri_commands::app_essentials_set_verbose_logging,
            app_essentials::tauri_commands::app_essentials_copy_debug_info,
            app_essentials::tauri_commands::app_essentials_export_debug_dump,
            app_essentials::tauri_commands::app_essentials_open_log_file,
            app_essentials::tauri_commands::app_essentials_open_logs_folder,
            app_essentials::tauri_commands::app_essentials_read_log_tail,
            app_essentials::tauri_commands::app_essentials_log_client_event
        ])
        .run(tauri::generate_context!())
        .expect("error while running Perfalyzer desktop application");
}
