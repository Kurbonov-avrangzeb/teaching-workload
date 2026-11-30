package com.kurbonov.teaching_workload

import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.app.Activity
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        val database = Store(applicationContext)
        val executor = Executors.newSingleThreadExecutor()
        MethodChannel(engine.dartExecutor.binaryMessenger, "teaching_workload/storage")
            .setMethodCallHandler { call, reply ->
                executor.execute {
                    try {
                        when (call.method) {
                            "load" -> {
                                val snapshot = database.readableDatabase
                                    .rawQuery("SELECT content FROM snapshot WHERE id = 1", null)
                                    .use { if (it.moveToFirst()) it.getString(0) else null }
                                runOnUiThread { reply.success(snapshot) }
                            }
                            "save" -> {
                                val values = ContentValues().apply {
                                    put("id", 1)
                                    put("content", call.arguments as String)
                                }
                                database.writableDatabase.insertWithOnConflict(
                                    "snapshot", null, values, SQLiteDatabase.CONFLICT_REPLACE
                                ).also { check(it != -1L) }
                                runOnUiThread { reply.success(null) }
                            }
                            else -> runOnUiThread { reply.notImplemented() }
                        }
                    } catch (error: Exception) {
                        runOnUiThread { reply.error("storage", error.message, null) }
                    }
                }
            }
        MethodChannel(engine.dartExecutor.binaryMessenger, "teaching_workload/reports")
            .setMethodCallHandler { call, reply ->
                val mime = call.argument<String>("mime") ?: "application/octet-stream"
                try {
                    when (call.method) {
                        "save" -> {
                            val bytes = call.argument<ByteArray>("bytes")
                            if (pendingReport != null || bytes == null) {
                                reply.error("save", "A report is already pending or missing", null)
                                return@setMethodCallHandler
                            }
                            pendingReport = PendingReport(bytes, reply)
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                                addCategory(Intent.CATEGORY_OPENABLE)
                                type = mime
                                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name"))
                            }
                            try {
                                startActivityForResult(intent, saveReportRequest)
                            } catch (error: Exception) {
                                pendingReport = null
                                throw error
                            }
                        }
                        "open", "share" -> {
                            val uri = Uri.parse(requireNotNull(call.argument<String>("uri")))
                            val intent = if (call.method == "share") {
                                Intent(Intent.ACTION_SEND).apply {
                                    type = mime
                                    putExtra(Intent.EXTRA_STREAM, uri)
                                    clipData = android.content.ClipData.newRawUri("Отчёт", uri)
                                }
                            } else {
                                Intent(Intent.ACTION_VIEW).setDataAndType(uri, mime)
                            }
                            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(if (call.method == "share") Intent.createChooser(intent, null) else intent)
                            reply.success(null)
                        }
                        else -> reply.notImplemented()
                    }
                } catch (error: Exception) {
                    reply.error("reports", error.message, null)
                }
            }
        closeStorage = {
            executor.execute { database.close() }
            executor.shutdown()
        }
    }

    private data class PendingReport(val bytes: ByteArray, val reply: MethodChannel.Result)
    private var pendingReport: PendingReport? = null
    private val saveReportRequest = 28141

    @Deprecated("Uses the FlutterActivity activity result callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveReportRequest) return
        val report = pendingReport ?: return
        pendingReport = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            report.reply.success(null)
            return
        }
        Thread {
            try {
                requireNotNull(contentResolver.openOutputStream(uri, "w")).use { output ->
                    output.write(report.bytes)
                }
                runOnUiThread { report.reply.success(uri.toString()) }
            } catch (error: Exception) {
                runOnUiThread { report.reply.error("save", error.message, null) }
            }
        }.start()
    }

    private var closeStorage: (() -> Unit)? = null

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "teaching_workload/storage")
            .setMethodCallHandler(null)
        MethodChannel(engine.dartExecutor.binaryMessenger, "teaching_workload/reports")
            .setMethodCallHandler(null)
        pendingReport = null
        closeStorage?.invoke()
        closeStorage = null
        super.cleanUpFlutterEngine(engine)
    }

    private class Store(context: Context) : SQLiteOpenHelper(context, "workload.db", null, 1) {
        override fun onCreate(db: SQLiteDatabase) {
            db.execSQL("CREATE TABLE snapshot (id INTEGER PRIMARY KEY, content TEXT NOT NULL)")
        }

        override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) {
            error("Unsupported schema upgrade: $oldVersion to $newVersion")
        }
    }
}
