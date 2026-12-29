package com.clipvault.android.core

object Constants {
    const val PROTOCOL_VERSION = 1
    const val SERVICE_TYPE = "_clipvault._tcp."
    const val DEFAULT_PORT = 47821

    const val NOTIFICATION_CHANNEL_ID = "clipvault_sync"
    const val NOTIFICATION_ID_SYNC = 1001

    const val ACTION_START_SYNC = "com.clipvault.android.ACTION_START_SYNC"
    const val ACTION_STOP_SYNC = "com.clipvault.android.ACTION_STOP_SYNC"
    const val ACTION_SEND_CLIPBOARD = "com.clipvault.android.ACTION_SEND_CLIPBOARD"
    const val ACTION_RETRY_QUEUE = "com.clipvault.android.ACTION_RETRY_QUEUE"

    const val MAX_IMAGE_DIMENSION_PX = 2048
    const val JPEG_COMPRESS_QUALITY = 85
}
