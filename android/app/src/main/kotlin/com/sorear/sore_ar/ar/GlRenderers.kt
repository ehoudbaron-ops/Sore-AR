package com.sorear.sore_ar.ar

import android.opengl.GLES11Ext
import android.opengl.GLES20
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

/**
 * Rendu OpenGL ES 2.0 du flux caméra ARCore (texture OES externe).
 */
class CameraBackgroundRenderer {
    var textureId: Int = -1
        private set

    private var program = 0
    private var positionAttrib = 0
    private var texCoordAttrib = 0

    private val quadCoords: FloatBuffer = ByteBuffer
        .allocateDirect(QUAD_COORDS.size * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()
        .apply {
            put(QUAD_COORDS)
            position(0)
        }

    private val quadTexCoords: FloatBuffer = ByteBuffer
        .allocateDirect(8 * 4)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer()

    fun createOnGlThread() {
        val textures = IntArray(1)
        GLES20.glGenTextures(1, textures, 0)
        textureId = textures[0]

        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_WRAP_S,
            GLES20.GL_CLAMP_TO_EDGE
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_WRAP_T,
            GLES20.GL_CLAMP_TO_EDGE
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_MIN_FILTER,
            GLES20.GL_LINEAR
        )
        GLES20.glTexParameteri(
            GLES11Ext.GL_TEXTURE_EXTERNAL_OES,
            GLES20.GL_TEXTURE_MAG_FILTER,
            GLES20.GL_LINEAR
        )

        val vertexShader = compileShader(GLES20.GL_VERTEX_SHADER, VERTEX_SHADER)
        val fragmentShader = compileShader(GLES20.GL_FRAGMENT_SHADER, FRAGMENT_SHADER)
        program = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, vertexShader)
            GLES20.glAttachShader(it, fragmentShader)
            GLES20.glLinkProgram(it)
        }
        positionAttrib = GLES20.glGetAttribLocation(program, "a_Position")
        texCoordAttrib = GLES20.glGetAttribLocation(program, "a_TexCoord")
    }

    fun draw(frame: Frame) {
        if (frame.hasDisplayGeometryChanged()) {
            quadCoords.position(0)
            quadTexCoords.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES,
                quadCoords,
                Coordinates2d.TEXTURE_NORMALIZED,
                quadTexCoords
            )
        }

        if (frame.timestamp == 0L) return

        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)

        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)

        quadCoords.position(0)
        quadTexCoords.position(0)

        GLES20.glVertexAttribPointer(positionAttrib, 2, GLES20.GL_FLOAT, false, 0, quadCoords)
        GLES20.glVertexAttribPointer(texCoordAttrib, 2, GLES20.GL_FLOAT, false, 0, quadTexCoords)

        GLES20.glEnableVertexAttribArray(positionAttrib)
        GLES20.glEnableVertexAttribArray(texCoordAttrib)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(positionAttrib)
        GLES20.glDisableVertexAttribArray(texCoordAttrib)

        GLES20.glDepthMask(true)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
    }

    companion object {
        private val QUAD_COORDS = floatArrayOf(
            -1.0f, -1.0f,
            1.0f, -1.0f,
            -1.0f, 1.0f,
            1.0f, 1.0f
        )

        private const val VERTEX_SHADER = """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() {
                gl_Position = a_Position;
                v_TexCoord = a_TexCoord;
            }
        """

        private const val FRAGMENT_SHADER = """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES sTexture;
            void main() {
                gl_FragColor = texture2D(sTexture, v_TexCoord);
            }
        """
    }
}

/**
 * Rendu OpenGL ES 2.0 des points 3D ancrés (cercles lissés) et des segments de mesure
 * avec buffers réutilisés (zéro allocation par frame).
 */
class Measurement3DRenderer {
    private var lineProgram = 0
    private var linePosAttrib = 0
    private var lineMvpUniform = 0
    private var lineColorUniform = 0

    private var pointProgram = 0
    private var pointPosAttrib = 0
    private var pointMvpUniform = 0
    private var pointColorUniform = 0
    private var pointSizeUniform = 0

    private var pointBuffer: FloatBuffer = allocateFloatBuffer(MAX_INITIAL_FLOATS)
    private var lineBuffer: FloatBuffer = allocateFloatBuffer(MAX_INITIAL_FLOATS)

    fun createOnGlThread() {
        val lineVs = compileShader(GLES20.GL_VERTEX_SHADER, LINE_VERTEX_SHADER)
        val lineFs = compileShader(GLES20.GL_FRAGMENT_SHADER, LINE_FRAGMENT_SHADER)
        lineProgram = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, lineVs)
            GLES20.glAttachShader(it, lineFs)
            GLES20.glLinkProgram(it)
        }
        linePosAttrib = GLES20.glGetAttribLocation(lineProgram, "a_Position")
        lineMvpUniform = GLES20.glGetUniformLocation(lineProgram, "u_MvpMatrix")
        lineColorUniform = GLES20.glGetUniformLocation(lineProgram, "u_Color")

        val pointVs = compileShader(GLES20.GL_VERTEX_SHADER, POINT_VERTEX_SHADER)
        val pointFs = compileShader(GLES20.GL_FRAGMENT_SHADER, POINT_FRAGMENT_SHADER)
        pointProgram = GLES20.glCreateProgram().also {
            GLES20.glAttachShader(it, pointVs)
            GLES20.glAttachShader(it, pointFs)
            GLES20.glLinkProgram(it)
        }
        pointPosAttrib = GLES20.glGetAttribLocation(pointProgram, "a_Position")
        pointMvpUniform = GLES20.glGetUniformLocation(pointProgram, "u_MvpMatrix")
        pointColorUniform = GLES20.glGetUniformLocation(pointProgram, "u_Color")
        pointSizeUniform = GLES20.glGetUniformLocation(pointProgram, "u_PointSize")
    }

    fun drawPointsAndLines(
        vpMatrix: FloatArray,
        pointCoords: FloatArray,
        lineCoords: FloatArray
    ) {
        if (pointCoords.isEmpty() && lineCoords.isEmpty()) return

        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glEnable(GLES20.GL_BLEND)
        GLES20.glBlendFunc(GLES20.GL_SRC_ALPHA, GLES20.GL_ONE_MINUS_SRC_ALPHA)

        if (lineCoords.isNotEmpty()) {
            if (lineBuffer.capacity() < lineCoords.size) {
                lineBuffer = allocateFloatBuffer(lineCoords.size * 2)
            }
            lineBuffer.clear()
            lineBuffer.put(lineCoords)
            lineBuffer.position(0)

            GLES20.glUseProgram(lineProgram)
            GLES20.glUniformMatrix4fv(lineMvpUniform, 1, false, vpMatrix, 0)
            GLES20.glLineWidth(8.0f)
            GLES20.glUniform4f(lineColorUniform, 1.0f, 1.0f, 1.0f, 0.96f)
            GLES20.glVertexAttribPointer(linePosAttrib, 3, GLES20.GL_FLOAT, false, 0, lineBuffer)
            GLES20.glEnableVertexAttribArray(linePosAttrib)
            GLES20.glDrawArrays(GLES20.GL_LINES, 0, lineCoords.size / 3)
            GLES20.glDisableVertexAttribArray(linePosAttrib)
        }

        if (pointCoords.isNotEmpty()) {
            if (pointBuffer.capacity() < pointCoords.size) {
                pointBuffer = allocateFloatBuffer(pointCoords.size * 2)
            }
            pointBuffer.clear()
            pointBuffer.put(pointCoords)
            pointBuffer.position(0)

            GLES20.glUseProgram(pointProgram)
            GLES20.glUniformMatrix4fv(pointMvpUniform, 1, false, vpMatrix, 0)
            GLES20.glUniform4f(pointColorUniform, 1.0f, 0.70f, 0.0f, 1.0f)
            GLES20.glUniform1f(pointSizeUniform, 32.0f)
            GLES20.glVertexAttribPointer(pointPosAttrib, 3, GLES20.GL_FLOAT, false, 0, pointBuffer)
            GLES20.glEnableVertexAttribArray(pointPosAttrib)
            GLES20.glDrawArrays(GLES20.GL_POINTS, 0, pointCoords.size / 3)
            GLES20.glDisableVertexAttribArray(pointPosAttrib)
        }

        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
    }

    companion object {
        private const val MAX_INITIAL_FLOATS = 512

        private fun allocateFloatBuffer(floatCount: Int): FloatBuffer =
            ByteBuffer.allocateDirect(floatCount * 4)
                .order(ByteOrder.nativeOrder())
                .asFloatBuffer()

        private const val LINE_VERTEX_SHADER = """
            uniform mat4 u_MvpMatrix;
            attribute vec4 a_Position;
            void main() {
                gl_Position = u_MvpMatrix * a_Position;
            }
        """

        private const val LINE_FRAGMENT_SHADER = """
            precision mediump float;
            uniform vec4 u_Color;
            void main() {
                gl_FragColor = u_Color;
            }
        """

        private const val POINT_VERTEX_SHADER = """
            uniform mat4 u_MvpMatrix;
            uniform float u_PointSize;
            attribute vec4 a_Position;
            void main() {
                gl_Position = u_MvpMatrix * a_Position;
                gl_PointSize = u_PointSize;
            }
        """

        private const val POINT_FRAGMENT_SHADER = """
            precision mediump float;
            uniform vec4 u_Color;
            void main() {
                vec2 coord = gl_PointCoord - vec2(0.5);
                float dist = length(coord);
                if (dist > 0.5) discard;
                if (dist > 0.36) {
                    gl_FragColor = vec4(1.0, 1.0, 1.0, 1.0);
                } else {
                    gl_FragColor = u_Color;
                }
            }
        """
    }
}

private fun compileShader(type: Int, source: String): Int {
    val shader = GLES20.glCreateShader(type)
    GLES20.glShaderSource(shader, source)
    GLES20.glCompileShader(shader)
    return shader
}
