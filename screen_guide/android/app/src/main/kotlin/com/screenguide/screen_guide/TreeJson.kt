package com.screenguide.screen_guide

import com.screenguide.screen_guide.logic.Box
import com.screenguide.screen_guide.logic.TreeCapture
import com.screenguide.screen_guide.logic.TreeNode
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

// 트리 한 장(TreeCapture)을 파일로 쓰고 읽는다. 접근성 서비스가 쓰고, Analyzer가 읽는다.
// Android의 org.json을 써서 JVM 단위 시험에서는 돌지 않는다(N3). 형식이 단순해 기기 확인으로 충분하다.
//
// 형식: {"packageName", "activity", "windowTitle", "nodes":[{"text","desc","viewId","className","box":[l,t,r,b],"clickable","visible","depth"}]}
object TreeJson {
    fun write(c: TreeCapture, file: File) {
        val nodes = JSONArray()
        for (n in c.nodes) nodes.put(JSONObject().apply {
            put("text", n.text ?: JSONObject.NULL)
            put("desc", n.desc ?: JSONObject.NULL)
            put("viewId", n.viewId ?: JSONObject.NULL)
            put("className", n.className ?: JSONObject.NULL)
            put("box", JSONArray(listOf(n.box.left, n.box.top, n.box.right, n.box.bottom)))
            put("clickable", n.clickable)
            put("visible", n.visible)
            put("depth", n.depth)
        })
        val root = JSONObject().apply {
            put("packageName", c.packageName)
            put("activity", c.activity ?: JSONObject.NULL)
            put("windowTitle", c.windowTitle ?: JSONObject.NULL)
            put("nodes", nodes)
        }
        file.writeText(root.toString())
    }

    /** 파일이 없거나 형식이 틀리면 null → Analyzer는 사진(OCR) 경로로 간다. */
    fun read(file: File): TreeCapture? = try {
        val o = JSONObject(file.readText())
        val arr = o.getJSONArray("nodes")
        val nodes = (0 until arr.length()).map { i ->
            val n = arr.getJSONObject(i)
            val b = n.getJSONArray("box")
            TreeNode(
                text = n.optStringOrNull("text"),
                desc = n.optStringOrNull("desc"),
                viewId = n.optStringOrNull("viewId"),
                className = n.optStringOrNull("className"),
                box = Box(b.getInt(0), b.getInt(1), b.getInt(2), b.getInt(3)),
                clickable = n.optBoolean("clickable"),
                visible = n.optBoolean("visible", true),
                depth = n.optInt("depth"),
            )
        }
        TreeCapture(o.getString("packageName"), o.optStringOrNull("activity"), o.optStringOrNull("windowTitle"), nodes)
    } catch (e: Exception) { null }

    private fun JSONObject.optStringOrNull(k: String): String? = if (isNull(k)) null else optString(k, "").ifEmpty { null }
}
