-- ============================================================
-- 我爱看 · 数据库初始化脚本
-- ============================================================
-- 用法：
--   mysql -u root -p -e "CREATE DATABASE aikan DEFAULT CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;"
--   mysql -u root -p aikan < init.sql
--
-- 内容：
--   · 44 张表结构（DROP + CREATE，可重复执行）
--   · 5 张配置表的初始数据：系统开关、签到规则、积分任务、圈子分类、圈子横幅
--   · 1 个管理员账号（见文件末尾）
--
-- 不含任何业务数据：用户、帖子、评论、私信、订单等全部为空表。
-- ============================================================

SET NAMES utf8mb4;
SET FOREIGN_KEY_CHECKS = 0;

-- ------------------------------------------------------------
-- app_notices
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `app_notices`;
CREATE TABLE `app_notices` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '公告ID，主键',
  `title` varchar(60) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '标题，弹窗第一行。必填，最多 60 字',
  `content` varchar(1000) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '正文，支持换行（客户端按 \n 分段渲染）。最多 1000 字',
  `image_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '配图完整URL（含域名）。为空时弹窗顶部用品牌渐变横幅，不出现破图',
  `button_text` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '知道了' COMMENT '主按钮文字，默认「知道了」',
  `link_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'none' COMMENT '点击主按钮的去向：none=不跳转，external=打开外链，update=打开检查更新',
  `link_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT 'link_type=external 时的完整地址；其它情况为空',
  `audience` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'all' COMMENT '给谁看：all=所有人，logged_in=仅已登录，guest=仅未登录',
  `freq` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'once_day' COMMENT '弹出频率：every_launch=每次启动，once_day=每天一次，once=只弹一次（客户端记本地键）',
  `start_at` datetime DEFAULT NULL COMMENT '生效开始时间（北京时间）。NULL=立即生效',
  `end_at` datetime DEFAULT NULL COMMENT '生效结束时间（北京时间）。NULL=长期有效',
  `sort` int(11) NOT NULL DEFAULT '0' COMMENT '排序，小的先弹。同时生效时客户端只弹第一条',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'draft' COMMENT '状态：draft=草稿（不下发），active=生效，offline=已下线',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后更新时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_active` (`status`,`sort`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='App 启动公告：一次只弹一条，频控在客户端';

-- ------------------------------------------------------------
-- app_releases
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `app_releases`;
CREATE TABLE `app_releases` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '技术主键，不对外展示',
  `version_name` varchar(32) NOT NULL COMMENT '对外版本名，如 1.0.2',
  `version_code` int(10) unsigned NOT NULL COMMENT 'Android versionCode，如 2102；客户端只按整数比较',
  `min_version_code` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '最低可用版本；低于它的客户端必须更新，0 表示不强制',
  `size_bytes` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT 'APK 实际字节数，由服务端 HEAD 对象取得，不采信前端上报',
  `md5` char(32) NOT NULL DEFAULT '' COMMENT 'APK 的 MD5（小写 32 位）；COS ETag 不合规时留空',
  `object_key` varchar(255) NOT NULL COMMENT 'COS 对象 key，不含域名；换 CDN 时不用改数据',
  `notes` json DEFAULT NULL COMMENT '更新说明数组，如 ["修复头像缓存"]',
  `status` varchar(16) NOT NULL DEFAULT 'draft' COMMENT '发布状态：draft / published / offline',
  `published_at` datetime DEFAULT NULL COMMENT '发布时间（服务器本地时间，Asia/Shanghai）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '记录创建时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_version_code` (`version_code`),
  KEY `idx_status_code` (`status`,`version_code`)
) ENGINE=InnoDB AUTO_INCREMENT=33 DEFAULT CHARSET=utf8mb4 COMMENT='App 版本发布记录';

-- ------------------------------------------------------------
-- app_settings
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `app_settings`;
CREATE TABLE `app_settings` (
  `k` varchar(64) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '配置键',
  `v` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '配置值，一律按字符串存，读取方自己转',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后修改时间',
  PRIMARY KEY (`k`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='运行时配置';

-- ------------------------------------------------------------
-- articles
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `articles`;
CREATE TABLE `articles` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '文章ID，主键，自 1 起自增。只用于内部关联与排序，不对外展示',
  `author_id` bigint(20) unsigned NOT NULL COMMENT '作者用户ID，对应 users.id。发帖时从令牌解出，不接受客户端上报',
  `article_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'image_text' COMMENT '文章形态：image_text=图文（文字与图片穿插），video=视频（单个视频，可带附加音频）',
  `title` varchar(80) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '标题，必填。瀑布流卡片、分享卡片、搜索结果都显示它',
  `cover_key` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '封面在桶内的路径，不含域名。视频自动截帧失败且用户未自选时为空，列表显示占位块',
  `cover_width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '封面像素宽。瀑布流要提前算卡片高度，所以必须和路径一起存',
  `cover_height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '封面像素高。卡片高度 = 列宽 × cover_height / cover_width',
  `media_count` smallint(5) unsigned NOT NULL DEFAULT '0' COMMENT '本条文章有几个媒体（不含封面）。图文最多 9，视频固定 1',
  `visibility` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'public' COMMENT '可见范围：public=公开，private=仅自己。followers/members/paid/circle 为预留值，本期接口只接受 public 与 private',
  `price_cents` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '付费金额，单位分。仅 visibility=paid 时有意义，本期预留不判定',
  `circle_id` bigint(20) unsigned DEFAULT NULL COMMENT '所属圈子ID。圈子表尚未建立，本期恒为 NULL，接口不接收',
  `comment_visibility` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'public' COMMENT '谁能评论，与「谁能看」是两个维度，所以单独一列。本期固定 public，不接收参数',
  `audio_media_id` bigint(20) unsigned DEFAULT NULL COMMENT '视频帖的附加音频，对应 media_assets.id。与视频原声同时播放，服务端不做混音',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'uploading' COMMENT 'uploading=骨架已建媒体未齐，pending=待审核，rejected=已驳回，published=已发布对外可见，deleted=作者已软删，abandoned=作者主动放弃',
  `reviewer_id` bigint(20) unsigned DEFAULT NULL COMMENT '审核人 users.id；NULL=还没审',
  `review_note` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '驳回理由，下发给作者；通过时为空',
  `reviewed_at` datetime DEFAULT NULL COMMENT '审核时间',
  `published_at` datetime DEFAULT NULL COMMENT '发布时间。排序一律用它而不是 created_at：存过骨架再发布时，created_at 是骨架创建时间',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间），即提交骨架的时刻',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后更新时间（北京时间），任何字段变更时自动刷新',
  `extra` json DEFAULT NULL COMMENT '预留扩展字段，暂时不用',
  PRIMARY KEY (`id`),
  KEY `idx_type_status_published` (`article_type`,`status`,`published_at`),
  KEY `idx_author_published` (`author_id`,`status`,`published_at`),
  KEY `idx_circle_published` (`circle_id`,`status`,`published_at`),
  KEY `idx_status_published` (`status`,`published_at`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=24 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章主体：一条图文或一条视频都是一行，靠 article_type 区分';

-- ------------------------------------------------------------
-- article_blocks
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_blocks`;
CREATE TABLE `article_blocks` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '块ID，主键。提交骨架时返回给客户端，上传完成后用它定位要绑哪一块',
  `article_id` bigint(20) unsigned NOT NULL COMMENT '所属文章ID，对应 articles.id',
  `seq` smallint(5) unsigned NOT NULL DEFAULT '0' COMMENT '顺序号，从 0 起，决定渲染次序。拖拽排序就是改这个值',
  `block_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '块类型：text=文字段落，image=图片，video=视频。音频不占块，它是视频的附属音轨',
  `text_content` mediumtext COLLATE utf8mb4_unicode_ci COMMENT '文字块的内容，纯文本。只有 block_type=text 时有值',
  `media_id` bigint(20) unsigned DEFAULT NULL COMMENT '媒体块指向 media_assets.id。签票时就写入（那时媒体还是 pending），用媒体状态判断能否发布',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_article_seq` (`article_id`,`seq`)
) ENGINE=InnoDB AUTO_INCREMENT=103 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='内容块：一行一块，顺序由 seq 决定，图文交错全靠它';

-- ------------------------------------------------------------
-- article_comments
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_comments`;
CREATE TABLE `article_comments` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `article_id` bigint(20) unsigned NOT NULL COMMENT '所属文章，articles.id',
  `author_id` bigint(20) unsigned NOT NULL COMMENT '评论人，与 articles.author_id 同口径',
  `content` varchar(500) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '评论文本，纯文本。不做富文本，避免 XSS 与样式兼容',
  `parent_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '父评论 id，0=一级评论；二期做回复时启用',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'published' COMMENT 'published=正常，deleted=已删（软删，保留行）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发表时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_article` (`article_id`,`status`,`created_at`,`id`) COMMENT '详情页评论列表：按文章取、过滤已删、时间正序',
  KEY `idx_author_created` (`author_id`,`created_at`,`id`) COMMENT '我的评论列表：按人取、时间倒序',
  KEY `idx_article_parent` (`article_id`,`parent_id`,`status`,`created_at`,`id`),
  KEY `idx_parent_created` (`parent_id`,`status`,`created_at`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=9 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章评论：软删保留行，便于审计与恢复';

-- ------------------------------------------------------------
-- article_comment_mentions
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_comment_mentions`;
CREATE TABLE `article_comment_mentions` (
  `comment_id` bigint(20) unsigned NOT NULL COMMENT '评论ID，对应 article_comments.id',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '被 @ 的用户ID，对应 users.id',
  `nickname_snapshot` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '发布当时被 @ 者的昵称。用户改名后回退显示用，正常渲染取 users 表的当前昵称',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '关联时间（北京时间）',
  PRIMARY KEY (`comment_id`,`user_id`),
  KEY `idx_user` (`user_id`,`comment_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章评论@关系：正文里存 @[用户ID] 标记，服务端按标记解析出这张表';

-- ------------------------------------------------------------
-- article_favorites
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_favorites`;
CREATE TABLE `article_favorites` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '收藏人，users.id',
  `article_id` bigint(20) unsigned NOT NULL COMMENT '被收藏的文章，articles.id',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '收藏时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_user_article` (`user_id`,`article_id`) COMMENT '同一人同一篇只能收藏一次，防重复点击',
  KEY `idx_user_created` (`user_id`,`created_at`,`id`) COMMENT '我的收藏列表：按收藏时间倒序，游标分页',
  KEY `idx_article` (`article_id`) COMMENT '某篇被收藏数、判断当前用户是否已收藏'
) ENGINE=InnoDB AUTO_INCREMENT=9 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章收藏：一人一篇一行，取消收藏即删行';

-- ------------------------------------------------------------
-- article_mentions
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_mentions`;
CREATE TABLE `article_mentions` (
  `article_id` bigint(20) unsigned NOT NULL COMMENT '文章ID，对应 articles.id',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '被 @ 的用户ID，对应 users.id',
  `nickname_snapshot` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '发布当时被 @ 者的昵称。用户改名后回退显示用，正常渲染取 users 表的当前昵称',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '关联时间（北京时间）',
  PRIMARY KEY (`article_id`,`user_id`),
  KEY `idx_user` (`user_id`,`article_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章@关系：正文里存 @[用户ID] 标记，服务端按标记解析出这张表';

-- ------------------------------------------------------------
-- article_topics
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `article_topics`;
CREATE TABLE `article_topics` (
  `article_id` bigint(20) unsigned NOT NULL COMMENT '文章ID，对应 articles.id',
  `topic_id` bigint(20) unsigned NOT NULL COMMENT '话题ID，对应 topics.id',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '关联时间（北京时间）',
  PRIMARY KEY (`article_id`,`topic_id`),
  KEY `idx_topic` (`topic_id`,`article_id`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='文章↔话题关联：联合主键天然去重，同一篇文章不会重复挂同一个话题';

-- ------------------------------------------------------------
-- chat_conversations
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `chat_conversations`;
CREATE TABLE `chat_conversations` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '会话ID，接口路径里用它',
  `user_low_id` bigint(20) unsigned NOT NULL COMMENT '两人中 users.id 较小的一方，程序规范化后写入，保证 A→B 与 B→A 是同一条',
  `user_high_id` bigint(20) unsigned NOT NULL COMMENT '两人中 users.id 较大的一方',
  `last_msg_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '最后一条消息ID，0 表示刚建会话还没说话。排序与游标都用它',
  `last_msg_at` datetime DEFAULT NULL COMMENT '最后一条消息时间，仅展示用',
  `last_msg_preview` varchar(120) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '列表页预览文字，图片存「[图片]」。冗余一列让列表页零 JOIN',
  `low_unread` int(10) unsigned NOT NULL DEFAULT '0' COMMENT 'user_low 的未读条数',
  `high_unread` int(10) unsigned NOT NULL DEFAULT '0' COMMENT 'user_high 的未读条数',
  `low_sent` int(10) unsigned NOT NULL DEFAULT '0' COMMENT 'user_low 发出的总条数，陌生人限额判断用',
  `high_sent` int(10) unsigned NOT NULL DEFAULT '0' COMMENT 'user_high 发出的总条数',
  `low_deleted_at` datetime DEFAULT NULL COMMENT 'user_low 删除会话的时间，非空则该侧列表不显示；对方再发消息时清空复活',
  `high_deleted_at` datetime DEFAULT NULL COMMENT 'user_high 删除会话的时间，同上',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '建会话时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后更新时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_pair` (`user_low_id`,`user_high_id`) COMMENT '两人之间只能有一条会话，并发发起靠它挡住',
  KEY `idx_low_last` (`user_low_id`,`last_msg_id`) COMMENT '我的会话列表：按最后消息倒序',
  KEY `idx_high_last` (`user_high_id`,`last_msg_id`) COMMENT '对方视角的会话列表'
) ENGINE=InnoDB AUTO_INCREMENT=7 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='私信会话：两个人一行，未读与删除状态各存两列';

-- ------------------------------------------------------------
-- chat_images
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `chat_images`;
CREATE TABLE `chat_images` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `message_id` bigint(20) unsigned NOT NULL COMMENT '所属消息 chat_messages.id，一对一',
  `uploader_id` bigint(20) unsigned NOT NULL COMMENT '上传者 users.id，用于追责与配额',
  `object_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '桶内路径，不含域名，形如 app/chat/2026/11/21/xxx.jpg',
  `width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素宽，气泡按比例铺，防跳版',
  `height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素高',
  `size_bytes` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '字节数',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'ready' COMMENT 'ready=可用，deleted=已删（COS 文件不动）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '上传时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_message` (`message_id`) COMMENT '一条消息只能挂一张图',
  KEY `idx_uploader` (`uploader_id`,`created_at`) COMMENT '按人查他传过哪些图'
) ENGINE=InnoDB AUTO_INCREMENT=4 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='私信图片：元数据表，文件本身在 COS';

-- ------------------------------------------------------------
-- chat_messages
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `chat_messages`;
CREATE TABLE `chat_messages` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '消息ID，自增即时间序，翻页游标就是它',
  `conversation_id` bigint(20) unsigned NOT NULL COMMENT '所属会话，chat_conversations.id',
  `sender_id` bigint(20) unsigned NOT NULL COMMENT '发送者 users.id，从令牌解出，不接受客户端上报',
  `msg_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'text' COMMENT 'text=文字（含 emoji）/image=图片',
  `content` varchar(2000) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '文字内容。emoji 是 4 字节字符，靠 utf8mb4 存',
  `client_msg_id` char(36) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '客户端生成的 UUID，用于发送重试去重。NULL 不参与唯一判断',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'normal' COMMENT 'normal=正常，recalled=已撤回（保留行，内容清空）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发送时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变更时间，撤回时自动刷新。增量拉取靠它带回被修改的旧消息',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_client` (`conversation_id`,`client_msg_id`) COMMENT '同一会话内同一个 UUID 只落一条，重试不会发两次',
  KEY `idx_conv` (`conversation_id`,`id`) COMMENT '会话内翻页与增量拉取',
  KEY `idx_conv_updated` (`conversation_id`,`updated_at`) COMMENT '增量拉取时带回被撤回的消息'
) ENGINE=InnoDB AUTO_INCREMENT=29 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='私信消息：一条消息一行，撤回是改状态不是删行';

-- ------------------------------------------------------------
-- circles
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `circles`;
CREATE TABLE `circles` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '小圈子ID，主键。视频帖固定绑 99（kind=video 的那个）',
  `name` varchar(24) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '小圈子名称，如「二次元」。全局唯一，改名前先想清楚',
  `icon_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '图标完整URL（含域名）。由需求方手工维护。为空时App显示名称首字占位块',
  `cover_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '详情页顶部封面完整URL。为空时App用图标放大模糊兜底，不会出现白板',
  `intro` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '详情页描述。为空时详情页不显示这一段',
  `rules_text` mediumtext COLLATE utf8mb4_unicode_ci COMMENT '版规/注意事项，圈子介绍页展示；只归后台维护',
  `group_key` varchar(24) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '所属分组键：gallery=精选图集，tech=技术专区，life=生活杂谈，official=官方发布，video=视频(不显示)。标题与顺序写死在App，库里只存键',
  `sort` int(11) NOT NULL DEFAULT '0' COMMENT '组内排序，小的在前。相同值按 id 升序',
  `post_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '已发布帖子数（冗余计数）。发布+1、删除-1，必须与articles同事务；合并或清理后跑一次重算',
  `member_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '成员数冗余计数，与 post_count 同模式，加入/退出/踢人同事务增减',
  `kind` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'normal' COMMENT '类型：normal=用户可选，video=系统自动绑定的视频圈(不出现在列表)',
  `visible` tinyint(1) NOT NULL DEFAULT '1' COMMENT '是否出现在圈子列表：1=显示，0=隐藏。video圈恒为0',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'active' COMMENT '状态：active=可用，paused=暂停(不在列表出现，已有帖子照常可见)',
  `post_role` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '谁能发帖：空=跟随分组（official 组仅管理员），all=所有人，admin=仅管理员',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_name` (`name`),
  KEY `idx_group` (`group_key`,`status`,`visible`,`sort`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=102 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='小圈子。广场「圈子」页的每一个格子';

-- ------------------------------------------------------------
-- circle_banners
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `circle_banners`;
CREATE TABLE `circle_banners` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '大图ID，主键',
  `image_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '图片完整URL（含域名）。宽高比建议 16:9',
  `link_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'none' COMMENT '点击去向：none=不跳转(一期全部如此)，circle=跳小圈子，article=跳帖子。跳转二期才开',
  `link_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '跳转目标ID。link_type=none 时为 0',
  `sort` int(11) NOT NULL DEFAULT '0' COMMENT '轮播顺序，小的在前',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'active' COMMENT '状态：active=生效，offline=下线(保留数据不删)',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_sort` (`status`,`sort`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='圈子页顶部轮播大图，最多 5 张';

-- ------------------------------------------------------------
-- circle_join_requests
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `circle_join_requests`;
CREATE TABLE `circle_join_requests` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `circle_id` bigint(20) unsigned NOT NULL COMMENT '申请加入的圈子',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '申请人 users.id',
  `note` varchar(100) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '申请留言',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'pending' COMMENT 'pending=待审批，approved=已通过，rejected=已驳回',
  `handled_by` bigint(20) unsigned DEFAULT NULL COMMENT '审批人 users.id',
  `handled_at` datetime DEFAULT NULL COMMENT '审批时间',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '申请时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_circle_status` (`circle_id`,`status`,`id`),
  KEY `idx_user` (`user_id`)
) ENGINE=InnoDB AUTO_INCREMENT=7 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='入圈申请。一人一圈同时只能有一个 pending（程序校验）';

-- ------------------------------------------------------------
-- circle_members
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `circle_members`;
CREATE TABLE `circle_members` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `circle_id` bigint(20) unsigned NOT NULL COMMENT '圈子 circles.id；权限跟圈子 id 走，圈删级联清',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '成员 users.id',
  `role` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'member' COMMENT '身份：owner=圈主(每圈≤2)，co_owner=副圈主，auditor=圈子审核，member=普通成员',
  `granted_by` bigint(20) unsigned DEFAULT NULL COMMENT '授予人 users.id；自主加入=本人 id，NULL=早期数据',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '加入时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_circle_user` (`circle_id`,`user_id`),
  KEY `idx_user` (`user_id`)
) ENGINE=InnoDB AUTO_INCREMENT=28 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='圈子成员与身份。一人一圈一行，role 只存最高身份';

-- ------------------------------------------------------------
-- content_review_logs
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `content_review_logs`;
CREATE TABLE `content_review_logs` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `target_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'article / product',
  `target_id` bigint(20) unsigned NOT NULL COMMENT '文章或商品 id',
  `action` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'submit=首次提交，revise=驳回后重提，approve=通过，reject=驳回',
  `operator_id` bigint(20) unsigned DEFAULT NULL COMMENT '操作人 users.id；submit/revise 时是作者，approve/reject 时是管理员',
  `note` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '驳回理由或备注',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发生时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_target` (`target_type`,`target_id`,`created_at`),
  KEY `idx_operator` (`operator_id`,`created_at`)
) ENGINE=InnoDB AUTO_INCREMENT=34 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='内容审核流水，纯审计，不参与读接口';

-- ------------------------------------------------------------
-- device_bans
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `device_bans`;
CREATE TABLE `device_bans` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT,
  `device_id` varchar(64) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'Android ID，16 位 hex',
  `reason` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '',
  `source_user_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '触发封禁的账号',
  `operator_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '执行封禁的管理员',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_device` (`device_id`)
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='设备封禁：一行一台设备，永久有效，删除行即解除';

-- ------------------------------------------------------------
-- guild_images
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `guild_images`;
CREATE TABLE `guild_images` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `message_id` bigint(20) unsigned NOT NULL COMMENT '所属消息 guild_messages.id，一对一',
  `uploader_id` bigint(20) unsigned NOT NULL COMMENT '上传者 users.id，用于追责与配额',
  `object_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '桶内路径，不含域名，形如 app/guild/2026/11/29/xxx.jpg',
  `width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素宽，气泡按比例铺，防跳版',
  `height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素高',
  `size_bytes` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '字节数',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'ready' COMMENT 'ready=可用，deleted=已删（COS 文件不动）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '上传时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_message` (`message_id`) COMMENT '一条消息只能挂一张图',
  KEY `idx_uploader` (`uploader_id`,`created_at`) COMMENT '按人查他传过哪些图'
) ENGINE=InnoDB AUTO_INCREMENT=5 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='群图片：元数据表，文件本身在 COS';

-- ------------------------------------------------------------
-- guild_members
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `guild_members`;
CREATE TABLE `guild_members` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `guild_id` bigint(20) unsigned NOT NULL COMMENT '群ID，guild_rooms.id',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '成员 users.id；任意角色（user/adminapps/admin）都能被拉进来',
  `joined_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '入群时间（北京时间）',
  `last_read_msg_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '已读游标：这个 id 之前（含）都算已读，未读数靠它算',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_guild_user` (`guild_id`,`user_id`) COMMENT '一人一群一行；重复拉人幂等，靠它挡住',
  KEY `idx_user` (`user_id`) COMMENT '我的群列表：先按 user 取全部群 id'
) ENGINE=InnoDB AUTO_INCREMENT=6 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='群成员：不存群内角色，管理权实时看 users.role 与 circle_members';

-- ------------------------------------------------------------
-- guild_messages
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `guild_messages`;
CREATE TABLE `guild_messages` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '消息ID，自增即时间序，翻页游标就是它',
  `guild_id` bigint(20) unsigned NOT NULL COMMENT '所属群 guild_rooms.id',
  `sender_id` bigint(20) unsigned NOT NULL COMMENT '发送者 users.id，从令牌解出，不接受客户端上报',
  `msg_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'text' COMMENT 'text=文字（含 emoji）/image=图片',
  `content` varchar(2000) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '文字内容；emoji 是 4 字节字符，靠 utf8mb4 存',
  `client_msg_id` char(36) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '客户端生成的 UUID，用于重试去重；NULL 不参与唯一判断',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'normal' COMMENT 'normal=正常，recalled=已撤回（保留行，内容清空）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发送时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变更时间；撤回时刷新，增量拉取靠它带回旧消息',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_guild_client` (`guild_id`,`client_msg_id`) COMMENT '同一群内同一个 UUID 只落一条，重试不会发两次',
  KEY `idx_guild` (`guild_id`,`id`) COMMENT '群内翻页与增量拉取',
  KEY `idx_guild_updated` (`guild_id`,`updated_at`) COMMENT '增量拉取时带回被撤回的消息'
) ENGINE=InnoDB AUTO_INCREMENT=57 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='群消息：一条一行，撤回是改状态不是删行';

-- ------------------------------------------------------------
-- guild_rooms
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `guild_rooms`;
CREATE TABLE `guild_rooms` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '群ID，接口路径里用它',
  `name` varchar(30) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '群名称，创建必填，管理员/圈主可改',
  `intro` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '群介绍，可空',
  `cover_key` varchar(255) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '群头像在桶内的路径，不含域名，形如 app/guild/cover/2026/11/29/xxx.png',
  `owner_id` bigint(20) unsigned NOT NULL COMMENT '创建者 users.id，只能是 admin（网页创建）',
  `circle_id` bigint(20) unsigned DEFAULT NULL COMMENT '绑定的内容圈子 circles.id；NULL=未绑定，仅 adminapps/admin 可管',
  `member_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '成员数，冗余计数；创建时要求 ≥ 3',
  `last_msg_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '最后一条消息ID，列表排序与游标都用它',
  `last_msg_at` datetime DEFAULT NULL COMMENT '最后一条消息时间，仅展示用',
  `last_msg_preview` varchar(120) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '列表页预览文字，图片存「[图片]」，列表零 JOIN',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'active' COMMENT 'active=正常，dissolved=已解散（软删，消息保留）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后更新时间',
  `dissolved_at` datetime DEFAULT NULL COMMENT '解散时间；NULL=未解散',
  `dissolved_by` bigint(20) unsigned DEFAULT NULL COMMENT '执行解散的 users.id',
  PRIMARY KEY (`id`),
  KEY `idx_circle` (`circle_id`) COMMENT '按圈反查绑定的群；删圈前要查',
  KEY `idx_status_last` (`status`,`last_msg_id`) COMMENT '后台列表与「活跃群」排序'
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='群聊：一个群一行；绑定圈子后圈主获得该群管理权';

-- ------------------------------------------------------------
-- home_banners
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `home_banners`;
CREATE TABLE `home_banners` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '横幅ID，主键',
  `group_key` varchar(24) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '归属分组：recommend=推荐，gallery=精选图集，tech=技术专区，life=生活杂谈，official=官方发布',
  `image_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '图片完整URL（含域名）。宽高比必须 2.35:1（约 2.4:1），宽度建议 1080',
  `link_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'none' COMMENT '点击去向：none=不跳，article=帖子(含视频)，circle=小圈子，url=外链',
  `link_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '跳转目标ID。link_type=article 是文章ID，circle 是圈子ID，其余为 0',
  `link_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '外链地址。仅 link_type=url 时使用，必须 http:// 或 https:// 开头',
  `sort` int(11) NOT NULL DEFAULT '0' COMMENT '同组多张时的顺序，小的在前。一期每组只用第一张',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'active' COMMENT '状态：active=生效，offline=下线（保留数据不删）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间）',
  PRIMARY KEY (`id`),
  KEY `idx_group` (`group_key`,`status`,`sort`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=6 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='首页分组横幅。每个分组一张，推荐页用 group_key=recommend';

-- ------------------------------------------------------------
-- media_assets
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `media_assets`;
CREATE TABLE `media_assets` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '媒体ID，主键',
  `article_id` bigint(20) unsigned NOT NULL COMMENT '所属文章ID。暂存区方案下文章先存在、媒体后上传，所以这一列永远有值，不存在无主的媒体',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '上传者用户ID，用于配额统计与追责',
  `media_kind` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '媒体种类：image=图片，video=视频，audio=附加音频，cover=视频封面（封面不属于任何块，单独一种）',
  `object_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '文件在桶内的路径，**不含域名**。完整地址由服务端用 CDN_BASE 拼接后返回，换域名只改一处配置',
  `width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素宽。瀑布流排版与防止图片加载后跳版都要用',
  `height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素高',
  `duration_ms` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '时长（毫秒），视频与音频才有值，图片为 0',
  `size_bytes` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '文件字节数，commit 时按 HEAD 返回的实际大小回填',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'pending' COMMENT '状态：pending=票据已签发但还没传完（或没回调），ready=已确认落桶可以引用',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间），即签票时刻',
  PRIMARY KEY (`id`),
  KEY `idx_article` (`article_id`),
  KEY `idx_user_created` (`user_id`,`created_at`)
) ENGINE=InnoDB AUTO_INCREMENT=104 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='媒体资源：一个文件一行，文件本身在 COS，这里只存路径与元数据';

-- ------------------------------------------------------------
-- orders
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `orders`;
CREATE TABLE `orders` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '订单ID',
  `order_no` varchar(24) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '对外订单号（年月日+序号），给用户看与客服核对',
  `buyer_id` bigint(20) unsigned NOT NULL COMMENT '买家 users.id',
  `seller_id` bigint(20) unsigned NOT NULL COMMENT '卖家 users.id',
  `product_id` bigint(20) unsigned NOT NULL COMMENT '商品ID，只做溯源，不参与展示',
  `title` varchar(60) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '下单时的商品标题快照',
  `cover_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '下单时的封面快照',
  `item_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '下单时的类型快照',
  `unit_points` int(10) unsigned NOT NULL COMMENT '下单时单价',
  `quantity` int(10) unsigned NOT NULL DEFAULT '1' COMMENT '数量',
  `total_points` int(10) unsigned NOT NULL COMMENT '买家支付总额 = 单价 × 数量',
  `fee_points` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '平台抽成，**下单时按当时比例算死**，改比例不影响历史订单',
  `seller_points` int(10) unsigned NOT NULL COMMENT '卖家实收 = total_points - fee_points',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'paid / processing / done / cancelled / refunding / refunded',
  `addr_name` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '收货人快照，虚拟商品为空',
  `addr_phone` varchar(20) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '电话快照',
  `addr_detail` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '详细地址快照',
  `handled_at` datetime DEFAULT NULL COMMENT '卖家点「我已处理」的时间',
  `auto_confirm_at` datetime DEFAULT NULL COMMENT '自动确认时间 = handled_at + N 天，**落列不现算**：改天数不该影响历史订单',
  `done_at` datetime DEFAULT NULL COMMENT '确认收货时间（手动或自动）',
  `closed_at` datetime DEFAULT NULL COMMENT '取消/退款完成时间',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '下单时间',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变动时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_order_no` (`order_no`),
  KEY `idx_buyer` (`buyer_id`,`id`) COMMENT '我买到的',
  KEY `idx_seller` (`seller_id`,`id`) COMMENT '我卖出的',
  KEY `idx_sweep_confirm` (`status`,`auto_confirm_at`) COMMENT '定时任务：自动确认',
  KEY `idx_sweep_paid` (`status`,`created_at`) COMMENT '定时任务：卖家超时未处理'
) ENGINE=InnoDB AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='商城订单，资金由平台托管到买家确认';

-- ------------------------------------------------------------
-- order_refunds
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `order_refunds`;
CREATE TABLE `order_refunds` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '退款单ID',
  `order_id` bigint(20) unsigned NOT NULL COMMENT '订单ID',
  `buyer_id` bigint(20) unsigned NOT NULL COMMENT '申请人（买家）',
  `seller_id` bigint(20) unsigned NOT NULL COMMENT '卖家',
  `points` int(10) unsigned NOT NULL COMMENT '退款爱看点，等于订单 total_points',
  `reason` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '买家填的原因',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'pending' COMMENT 'pending=待处理 approved=已退款 rejected=已驳回',
  `admin_id` bigint(20) unsigned DEFAULT NULL COMMENT '处理人 users.id',
  `admin_note` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '处理备注，会下发到买家',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '申请时间',
  `handled_at` datetime DEFAULT NULL COMMENT '处理时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_order` (`order_id`) COMMENT '一笔订单只能有一个进行中的退款单',
  KEY `idx_status` (`status`,`id`) COMMENT '后台待处理列表'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='退款单，原路退回爱看点';

-- ------------------------------------------------------------
-- point_sign_rules
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `point_sign_rules`;
CREATE TABLE `point_sign_rules` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `day_index` tinyint(3) unsigned NOT NULL COMMENT '连续第几天，1~7；超过 7 天按最大值给',
  `points` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '当天签到给多少',
  `enabled` tinyint(1) NOT NULL DEFAULT '1' COMMENT '0=该档位不启用',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后修改时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_day` (`day_index`) COMMENT '每天一档'
) ENGINE=InnoDB AUTO_INCREMENT=36 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='连续签到分值表，后台可改';

-- ------------------------------------------------------------
-- point_tasks
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `point_tasks`;
CREATE TABLE `point_tasks` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `code` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '任务标识，与客户端名词表一一对应；一旦上线就不再改名',
  `name` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '中文名，仅后台显示用，不下发给客户端',
  `points` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '每次完成给多少爱看点',
  `daily_limit` int(11) unsigned NOT NULL DEFAULT '1' COMMENT '每天最多计分几次',
  `once_only` tinyint(1) NOT NULL DEFAULT '0' COMMENT '1=终身只给一次（完善资料、设置头像这类）',
  `enabled` tinyint(1) NOT NULL DEFAULT '1' COMMENT '0=关闭，客户端不显示；预留任务全部为 0',
  `sort` int(11) NOT NULL DEFAULT '0' COMMENT '客户端展示顺序，小的在前',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后修改时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_code` (`code`) COMMENT 'code 唯一'
) ENGINE=InnoDB AUTO_INCREMENT=31 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='赚爱看点任务定义，后台可配';

-- ------------------------------------------------------------
-- products
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `products`;
CREATE TABLE `products` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '商品ID',
  `seller_id` bigint(20) unsigned NOT NULL COMMENT '卖家 users.id',
  `title` varchar(60) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '标题，上限 40 字（与帖子同一口径）',
  `description` varchar(2000) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '描述，纯文本',
  `item_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'physical' COMMENT 'physical=实物，virtual=虚拟（虚拟不需要收货地址）',
  `price_points` int(10) unsigned NOT NULL COMMENT '爱看点价格',
  `origin_points` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '划线价，0 表示不显示',
  `cover_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '封面 object_key，不含域名',
  `cover_width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '封面像素宽，列表算卡片高度用',
  `cover_height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '封面像素高',
  `stock` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '剩余可售数量，下单时在事务里扣',
  `sold_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '累计卖出，只增不减',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'on' COMMENT 'pending=待审核，on=在售，off=已下架，rejected=已驳回，deleted=已删除（软删，订单还要引用）',
  `reviewer_id` bigint(20) unsigned DEFAULT NULL COMMENT '审核人 users.id；NULL=还没审',
  `review_note` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '驳回理由，下发给卖家；通过时为空',
  `reviewed_at` datetime DEFAULT NULL COMMENT '审核时间',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发布时间',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变动时间',
  PRIMARY KEY (`id`),
  KEY `idx_status_id` (`status`,`id`) COMMENT '商城列表：只取在售，按发布时间倒序',
  KEY `idx_seller_id` (`seller_id`,`id`) COMMENT '我的商品'
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='商城商品，用户发布，用户购买';

-- ------------------------------------------------------------
-- product_images
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `product_images`;
CREATE TABLE `product_images` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `product_id` bigint(20) unsigned NOT NULL COMMENT '所属商品',
  `object_key` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '桶内路径，不含域名',
  `width` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素宽',
  `height` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '像素高',
  `sort` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '展示顺序，0 为封面',
  PRIMARY KEY (`id`),
  KEY `idx_product` (`product_id`,`sort`)
) ENGINE=InnoDB AUTO_INCREMENT=4 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='商品图，最多 9 张，第 0 张是封面';

-- ------------------------------------------------------------
-- sessions
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `sessions`;
CREATE TABLE `sessions` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '所属用户ID，对应 users.id',
  `access_hash` char(64) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '访问令牌的SHA256哈希，明文只在登录响应里出现一次，数据库永不存明文',
  `refresh_hash` char(64) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '刷新令牌的SHA256哈希，用于换取新的访问令牌',
  `prev_refresh_hash` char(64) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT '上一代刷新令牌的哈希。若这个值被再次提交，判定令牌被复制，作废该用户全部会话',
  `access_expires_at` datetime NOT NULL COMMENT '访问令牌过期时间，登录后 2 小时',
  `refresh_expires_at` datetime NOT NULL COMMENT '刷新令牌过期时间，登录后 30 天，过期需重新登录',
  `device` varchar(64) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '登录设备标识，客户端通过 X-Device 头上报，缺省时按 User-Agent 归类',
  `ip` varchar(45) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '登录时的客户端IP，支持 IPv6 最长 45 字符',
  `ua` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '完整 User-Agent，用于排查异常登录',
  `revoked_at` datetime DEFAULT NULL COMMENT '失效时间。非空表示该会话已退出或被强制作废，此后令牌一律不认',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '登录时间（北京时间）',
  `last_used_at` datetime DEFAULT NULL COMMENT '最近一次使用该会话发起请求的时间',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_access_hash` (`access_hash`),
  UNIQUE KEY `uk_refresh_hash` (`refresh_hash`),
  KEY `idx_user_id_revoked_at` (`user_id`,`revoked_at`),
  KEY `idx_refresh_expires_at` (`refresh_expires_at`)
) ENGINE=InnoDB AUTO_INCREMENT=55 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='登录会话：一行代表一台设备的一次登录，踢某台设备只需把该行 revoked_at 置值';

-- ------------------------------------------------------------
-- system_notifications
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `system_notifications`;
CREATE TABLE `system_notifications` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '收件人，对应 users.id',
  `code` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '触发原因：account_banned/account_unbanned/point_adjust/article_removed/comment_removed',
  `title` varchar(64) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '标题，写入时定型',
  `body` varchar(500) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '正文，列表行内展开显示',
  `ref_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT 'point_log / article / comment，空=无关联',
  `ref_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '关联对象 id，0=无',
  `is_read` tinyint(1) NOT NULL DEFAULT '0' COMMENT '0=未读，1=已读',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发生时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_once` (`user_id`,`code`,`ref_id`) COMMENT '同一件事只通知一次，防后台连点',
  KEY `idx_user_read` (`user_id`,`is_read`,`id`) COMMENT '未读数与「全部已读」',
  KEY `idx_user` (`user_id`,`id`) COMMENT '列表倒序翻页'
) ENGINE=InnoDB AUTO_INCREMENT=76 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='系统通知：管理员对用户的操作、平台对他的告知，一行一个收件人';

-- ------------------------------------------------------------
-- topics
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `topics`;
CREATE TABLE `topics` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '话题ID，主键',
  `name` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '话题名，入库前已归一化（去首尾 #、去空格、全角转半角）。唯一',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间（北京时间），首次有人用到这个话题时建',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_name` (`name`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='话题：发布时写进正文的 #标签，落成实体供以后做聚合页';

-- ------------------------------------------------------------
-- users
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `users`;
CREATE TABLE `users` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '用户ID，主键，自 1 起自增。只用于内部关联与排序，不对外展示',
  `member_code` bigint(20) unsigned DEFAULT NULL COMMENT '会员号码，给用户看的号。新注册用户由程序按「id + 10100」自动分配（自 10101 起）；1-10099 为靓号段，由后台手工指定',
  `is_vanity` tinyint(4) NOT NULL DEFAULT '0' COMMENT '是否靓号：0=普通号，1=靓号。由后台手工设置，程序只读来显示标识，不做任何号码判断',
  `nickname` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '昵称，注册时可不填，留空则自动生成「用户+4位数字」',
  `avatar_url` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '头像地址，空字符串表示尚未设置，界面显示默认头像',
  `cover_url` varchar(512) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '个人主页背景图完整URL（含域名）。空字符串=未设置，界面用品牌渐变兜底',
  `bio` varchar(80) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '个人简介，展示在个人主页',
  `gender` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'unknown' COMMENT '性别：male=男，female=女，unknown=未填写',
  `birthday` date DEFAULT NULL COMMENT '生日，NULL 表示未填写',
  `role` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'user' COMMENT '角色：user=普通用户，admin=管理员，用于后台权限判断',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'active' COMMENT '账号状态：active=正常，disabled=已禁用（登录被拒），deleted=已注销（保留行供历史数据关联）',
  `banned_until` datetime DEFAULT NULL COMMENT '封禁到期时间；status=disabled 且为 NULL 表示永久',
  `ban_reason` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '封禁理由，解封时清空',
  `chat_muted_until` datetime DEFAULT NULL COMMENT '私信禁言到期时间；NULL=未禁言',
  `comment_muted_until` datetime DEFAULT NULL COMMENT '评论禁言到期时间；NULL=未禁言',
  `mute_reason` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '当前禁言理由，解除时清空',
  `vip_expire_at` datetime DEFAULT NULL COMMENT '会员到期时间，NULL 表示从未开通或已过期，需与当前时间比较判断是否在有效期内',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '注册时间（北京时间）',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后更新时间（北京时间），任何字段变更时自动刷新',
  `extra` json DEFAULT NULL COMMENT '预留扩展字段，存放临时性配置，暂时不用',
  `following_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '关注了多少人，关注/取关时在同一事务里 ±1',
  `follower_count` int(10) unsigned NOT NULL DEFAULT '0' COMMENT '被多少人关注，同一事务里维护',
  `invited_by` bigint(20) unsigned DEFAULT NULL COMMENT '邀请人 users.id',
  `invited_at` datetime DEFAULT NULL COMMENT '归因时刻',
  `invite_source` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT 'link / post / manual',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_member_code` (`member_code`),
  KEY `idx_status_created_at` (`status`,`created_at`),
  KEY `idx_created_at` (`created_at`),
  KEY `idx_invited_by` (`invited_by`,`id`)
) ENGINE=InnoDB AUTO_INCREMENT=28 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户账号主体：一个人一行，不含邮箱手机号（那是登录凭证的属性）';

-- ------------------------------------------------------------
-- user_addresses
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_addresses`;
CREATE TABLE `user_addresses` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '地址ID',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '所属用户',
  `name` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '收货人',
  `phone` varchar(20) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '联系电话',
  `detail` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '详细地址',
  `is_default` tinyint(1) unsigned NOT NULL DEFAULT '0' COMMENT '默认地址：每人最多一条，写入时先把其它行清 0',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '创建时间',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变动时间',
  PRIMARY KEY (`id`),
  KEY `idx_user` (`user_id`,`is_default`)
) ENGINE=InnoDB AUTO_INCREMENT=3 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='收货地址';

-- ------------------------------------------------------------
-- user_blacklist
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_blacklist`;
CREATE TABLE `user_blacklist` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `blocker_id` bigint(20) unsigned NOT NULL COMMENT '发起拉黑的人',
  `blocked_id` bigint(20) unsigned NOT NULL COMMENT '被拉黑的人',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '拉黑时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_pair` (`blocker_id`,`blocked_id`) COMMENT '重复拉黑幂等',
  KEY `idx_blocked` (`blocked_id`) COMMENT '反查：我有没有被某人拉黑'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户黑名单：拉黑后双方都发不出消息';

-- ------------------------------------------------------------
-- user_follows
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_follows`;
CREATE TABLE `user_follows` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `follower_id` bigint(20) unsigned NOT NULL COMMENT '关注者 users.id',
  `followee_id` bigint(20) unsigned NOT NULL COMMENT '被关注者 users.id',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '关注时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_pair` (`follower_id`,`followee_id`) COMMENT '重复关注幂等',
  KEY `idx_follower` (`follower_id`,`created_at`) COMMENT '我关注了谁',
  KEY `idx_followee` (`followee_id`,`created_at`) COMMENT '谁关注了我'
) ENGINE=InnoDB AUTO_INCREMENT=5 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户关注关系：一个人关注一个人一行';

-- ------------------------------------------------------------
-- user_identities
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_identities`;
CREATE TABLE `user_identities` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '所属用户ID，对应 users.id',
  `provider` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '登录方式：email=邮箱密码，qq=QQ授权，phone=手机号验证码',
  `provider_uid` varchar(128) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '该方式的唯一标识：邮箱统一转小写 / QQ的openid / 手机号纯数字',
  `union_id` varchar(128) COLLATE utf8mb4_unicode_ci DEFAULT NULL COMMENT 'QQ unionid，用于同一开发者的多个应用识别同一用户，本期未使用',
  `credential_hash` varchar(255) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '密码哈希。邮箱注册存 bcrypt 或 Typecho 的 phpass（$P$开头）；QQ登录为空字符串',
  `verified` tinyint(4) NOT NULL DEFAULT '0' COMMENT '是否已验证：0=未验证，1=已验证。邮箱验证码通过后置1，未验证的凭证不允许登录',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '绑定时间（北京时间）',
  `last_login_at` datetime DEFAULT NULL COMMENT '最近一次用该方式登录的时间，NULL 表示绑定后从未登录过',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_provider_uid` (`provider`,`provider_uid`),
  UNIQUE KEY `uk_user_id_provider` (`user_id`,`provider`),
  KEY `idx_user_id` (`user_id`)
) ENGINE=InnoDB AUTO_INCREMENT=31 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='登录凭证：像钥匙串，一个用户可绑定邮箱、QQ、手机号多把钥匙，人本身在 users 表';

-- ------------------------------------------------------------
-- user_notifications
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_notifications`;
CREATE TABLE `user_notifications` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '收件人，对应 users.id',
  `actor_id` bigint(20) unsigned NOT NULL COMMENT '触发人，对应 users.id',
  `type` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT 'mention_article=发帖@我；mention_comment=评论@我；comment_article=评论我的帖子；reply_comment=回复我；follow_user=关注我',
  `target_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT 'article / comment / user',
  `target_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '目标 id：文章 id 或评论 id；关注类为 0',
  `article_id` bigint(20) unsigned NOT NULL DEFAULT '0' COMMENT '冗余一列：评论类提醒也要能跳到文章',
  `is_read` tinyint(1) NOT NULL DEFAULT '0' COMMENT '0=未读，1=已读',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发生时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_once` (`user_id`,`actor_id`,`type`,`target_id`) COMMENT '同一个人对同一目标同类型只提醒一次',
  KEY `idx_user_read` (`user_id`,`is_read`,`id`) COMMENT '未读数与「全部已读」',
  KEY `idx_user_type` (`user_id`,`type`,`id`) COMMENT '按格子翻页'
) ENGINE=InnoDB AUTO_INCREMENT=17 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='站内互动提醒：一个人对另一个人的一件事，一行';

-- ------------------------------------------------------------
-- user_points
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_points`;
CREATE TABLE `user_points` (
  `user_id` bigint(20) unsigned NOT NULL COMMENT '用户ID，对应 users.id，一人一行',
  `balance` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '当前余额（爱看点）',
  `total_earned` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '累计获得，只增不减，用于展示',
  `earned_auto` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '自然获得：只统计用户自己行为挣来的，排除后台人工调整；等级按它换算',
  `total_spent` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '累计消耗，只增不减，用于展示',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '首次建立时间',
  `updated_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP COMMENT '最后变动时间',
  PRIMARY KEY (`user_id`),
  KEY `idx_balance` (`balance`) COMMENT '后台按余额排序/筛选'
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='用户爱看点余额，一人一行';

-- ------------------------------------------------------------
-- user_point_logs
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_point_logs`;
CREATE TABLE `user_point_logs` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键，同时是游标',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '用户ID，对应 users.id',
  `change_amount` int(11) NOT NULL COMMENT '变动值，正数=获得，负数=消耗',
  `balance_after` int(11) unsigned NOT NULL COMMENT '变动后的余额，对账用：按时间连起来应等于当前 balance',
  `reason_code` varchar(32) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '原因：publish_article / publish_video / publish_comment / follow_user / sign_in / exchange_item / admin_adjust',
  `ref_type` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '关联对象类型：article / comment / user / date / item / admin',
  `ref_id` bigint(20) unsigned DEFAULT NULL COMMENT '关联对象ID。签到为 YYYYMMDD 整数；后台手动调分为 NULL（NULL 不参与唯一约束，允许一天多次）',
  `note` varchar(128) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '备注，仅后台可见；后台调分时必填原因',
  `operator_id` bigint(20) unsigned DEFAULT NULL COMMENT '操作人：后台管理员的 users.id。NULL 表示系统自动调整（非人操作）',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '发生时间（北京时间）',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_once` (`user_id`,`reason_code`,`ref_id`) COMMENT '同一用户同一原因同一目标只记一次，防「删了重发/取关再关注」刷分',
  KEY `idx_user_id` (`user_id`,`id`) COMMENT '明细页按人翻页',
  KEY `idx_user_reason_time` (`user_id`,`reason_code`,`created_at`) COMMENT '统计当天某类行为次数（每日上限）',
  KEY `idx_created_at` (`created_at`) COMMENT '后台按时间查全局流水'
) ENGINE=InnoDB AUTO_INCREMENT=66 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='爱看点流水，只增不删';

-- ------------------------------------------------------------
-- user_point_sign_ins
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_point_sign_ins`;
CREATE TABLE `user_point_sign_ins` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '主键',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '用户ID，对应 users.id',
  `sign_date` date NOT NULL COMMENT '签到日期（北京时间），一天一行',
  `streak_day` tinyint(3) unsigned NOT NULL DEFAULT '1' COMMENT '连续第几天，断了就从 1 重新计',
  `points` int(11) unsigned NOT NULL DEFAULT '0' COMMENT '当天实际到账分值，按当时的规则算，事后改规则不回填',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '签到时刻',
  PRIMARY KEY (`id`),
  UNIQUE KEY `uk_user_date` (`user_id`,`sign_date`) COMMENT '同一天只能签一次',
  KEY `idx_user_date` (`user_id`,`sign_date`) COMMENT '查昨天有没有签，用于算连续天数'
) ENGINE=InnoDB AUTO_INCREMENT=23 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='每日签到记录';

-- ------------------------------------------------------------
-- user_withdrawals
-- ------------------------------------------------------------
DROP TABLE IF EXISTS `user_withdrawals`;
CREATE TABLE `user_withdrawals` (
  `id` bigint(20) unsigned NOT NULL AUTO_INCREMENT COMMENT '提现单ID',
  `user_id` bigint(20) unsigned NOT NULL COMMENT '申请人',
  `points` int(10) unsigned NOT NULL COMMENT '提现爱看点',
  `account` varchar(120) COLLATE utf8mb4_unicode_ci NOT NULL COMMENT '收款方式原文：支付宝账号 / 微信号，由管理员人工核对',
  `status` varchar(16) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT 'pending' COMMENT 'pending=待审核 approved=已打款 rejected=已驳回',
  `admin_id` bigint(20) unsigned DEFAULT NULL COMMENT '处理人',
  `admin_note` varchar(200) COLLATE utf8mb4_unicode_ci NOT NULL DEFAULT '' COMMENT '处理备注，下发到用户',
  `created_at` datetime NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '申请时间',
  `handled_at` datetime DEFAULT NULL COMMENT '处理时间',
  PRIMARY KEY (`id`),
  KEY `idx_user` (`user_id`,`id`) COMMENT '我的提现记录',
  KEY `idx_status` (`status`,`id`) COMMENT '后台待审核'
) ENGINE=InnoDB AUTO_INCREMENT=2 DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci COMMENT='提现申请，100 爱看点 = 1 元，管理员人工打款';

-- ============================================================
-- 初始数据
-- ============================================================

-- app_settings：7 行
INSERT INTO `app_settings` (`k`,`v`,`updated_at`) VALUES
  ('order_auto_confirm_days','7','2026-11-26 19:05:59'),
  ('order_fee_percent','10','2026-11-26 19:05:59'),
  ('order_unhandled_cancel_days','3','2026-11-26 19:05:59'),
  ('review_article_enabled','1','2026-11-27 15:57:36'),
  ('review_product_enabled','1','2026-11-28 14:25:06'),
  ('withdraw_min_points','10000','2026-11-29 13:46:29'),
  ('withdraw_points_per_yuan','1000','2026-11-29 13:06:41');

-- point_sign_rules：7 行
INSERT INTO `point_sign_rules` (`id`,`day_index`,`points`,`enabled`,`updated_at`) VALUES
  (15,1,50,1,'2026-11-29 13:05:14'),
  (16,2,70,1,'2026-11-29 13:40:08'),
  (17,3,65,1,'2026-11-29 13:40:08'),
  (18,4,80,1,'2026-11-29 13:05:15'),
  (19,5,65,1,'2026-11-29 13:40:08'),
  (20,6,75,1,'2026-11-29 13:40:08'),
  (21,7,88,1,'2026-11-29 13:40:08');

-- point_tasks：10 行
INSERT INTO `point_tasks` (`id`,`code`,`name`,`points`,`daily_limit`,`once_only`,`enabled`,`sort`,`created_at`,`updated_at`) VALUES
  (21,'publish_article','发布图文帖',50,1,0,1,10,'2026-11-25 15:18:51','2026-11-29 13:04:38'),
  (22,'publish_video','发布视频',50,1,0,1,10,'2026-11-25 15:18:51','2026-11-29 13:04:44'),
  (23,'publish_comment','发表评论',20,3,0,1,30,'2026-11-25 15:18:51','2026-11-29 13:04:33'),
  (24,'follow_user','关注新朋友',10,5,0,1,40,'2026-11-25 15:18:51','2026-11-29 13:04:14'),
  (25,'share_article','分享帖子',0,1,0,0,50,'2026-11-25 15:18:51','2026-11-25 15:18:51'),
  (26,'like_article','点赞帖子',0,5,0,0,60,'2026-11-25 15:18:51','2026-11-25 15:18:51'),
  (27,'watch_video','观看视频',0,3,0,0,70,'2026-11-25 15:18:51','2026-11-25 15:18:51'),
  (28,'complete_profile','完善个人资料',200,1,1,1,45,'2026-11-25 15:18:51','2026-11-29 13:04:26'),
  (29,'set_avatar','设置头像',50,1,1,1,50,'2026-11-25 15:18:51','2026-11-25 15:18:51'),
  (30,'invite_user','邀请好友注册',300,5,0,1,35,'2026-11-25 15:18:51','2026-11-29 13:04:07');

-- circles：15 行
INSERT INTO `circles` (`id`,`name`,`icon_url`,`cover_url`,`intro`,`rules_text`,`group_key`,`sort`,`post_count`,`member_count`,`kind`,`visible`,`status`,`post_role`,`created_at`) VALUES
  (1,'二次元','','','','','gallery',10,3,2,'normal',1,'active','all','2026-11-18 01:02:09'),
  (2,'清凉一夏','','','','','gallery',20,0,2,'normal',1,'active','all','2026-11-18 01:02:09'),
  (3,'头像壁纸','','','','','gallery',30,1,2,'normal',1,'active','all','2026-11-18 01:02:09'),
  (4,'素人自拍','','','','','gallery',40,16,1,'normal',1,'active','all','2026-11-18 01:02:09'),
  (5,'教程分享','','','','','tech',10,0,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (6,'源码交流','','','','','tech',20,0,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (7,'AI 工具','','','','','tech',30,0,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (8,'软件推荐','','','','','tech',40,0,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (9,'美食分享','','','','','life',10,0,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (10,'旅行见闻','','','','','life',20,2,0,'normal',1,'active','all','2026-11-18 01:02:09'),
  (11,'更新公告','','','','','official',10,0,0,'normal',1,'active','admin','2026-11-18 01:02:09'),
  (12,'官方活动','','','','','official',20,0,0,'normal',1,'active','admin','2026-11-18 01:02:09'),
  (99,'视频专区','','','','','video',10,0,0,'video',0,'active','all','2026-11-18 01:02:09'),
  (100,'贩卖星光','','','','','life',50,0,0,'normal',1,'active','all','2026-11-30 15:31:44'),
  (101,'世界未解之谜','','','','','life',60,0,0,'normal',1,'active','all','2026-11-30 16:12:03');

-- ============================================================
-- 管理员账号
-- ============================================================
-- 邮箱 admin@example.com / 密码 Admin@123456
-- 首次登录后请立即在「设置 → 账号与安全」里改密码。
-- 如果不需要这个账号，删掉下面两条 INSERT 即可（不影响建表）。
INSERT INTO `users` (`id`, `member_code`, `nickname`, `role`, `status`, `created_at`)
VALUES (1, 10101, '管理员', 'admin', 'active', NOW());

INSERT INTO `user_identities` (`user_id`, `provider`, `provider_uid`, `credential_hash`, `verified`)
VALUES (1, 'email', 'admin@example.com', '$2a$12$rwWu6iHN9SyveccBuWuEd.mBybz4h2.1iwgz17M3BdcwJsL399c7S', 1);

SET FOREIGN_KEY_CHECKS = 1;
