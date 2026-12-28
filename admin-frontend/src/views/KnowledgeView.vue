<template>
  <p v-if="listError" class="alert error list-alert">{{ listError }}</p>

  <DataTable
    title="知识库文档"
    subtitle=""
    :columns="columns"
    :rows="pagedRows"
    :total="filteredDocs.length"
    :page="page"
    :size="size"
    :loading="loading"
    @page="setPage"
  >
    <template #actions>
      <div class="filters">
        <input v-model.trim="keyword" placeholder="标题 / 分类 / 文件名" @keyup.enter="load" />
        <button @click="load">查询</button>
      </div>
    </template>
    <template #cell-title="{ row }">
      <span class="doc-title" :title="row.title">{{ row.title }}</span>
    </template>
    <template #cell-category="{ row }">
      <span v-if="row.category" class="tag">{{ row.category }}</span>
      <span v-else>-</span>
    </template>
    <template #cell-file="{ row }">
      <span class="file-cell">
        <span class="doc-file" :title="row.fileName">{{ row.fileName || '-' }}</span>
        <span class="file-size">{{ formatSize(row.fileSize) }}</span>
      </span>
    </template>
    <template #cell-status="{ row }">
      <span class="status-cell">
        <span :class="['tag', statusClass(row.status)]">{{ statusLabel(row.status) }}</span>
        <span v-if="row.errorMsg" class="error-text" :title="row.errorMsg">{{ row.errorMsg }}</span>
      </span>
    </template>
    <template #cell-createdAt="{ row }">{{ formatTime(row.createdAt) }}</template>
    <template #rowActions="{ row }">
      <button class="danger-btn" @click="remove(row)">删除</button>
    </template>
  </DataTable>

  <section class="panel">
    <div class="panel-head">
      <div>
        <h2>上传知识文档</h2>
        <p>支持 PDF、EPUB、TXT、MD、HTML、DOCX 及图片（PNG / JPG / WebP），单个文件不超过100MB</p>
      </div>
    </div>
    <div class="upload-grid">
      <input
        ref="fileInput"
        type="file"
        accept=".pdf,.epub,.txt,.md,.markdown,.html,.htm,.docx,.png,.jpg,.jpeg,.webp,application/pdf,application/epub+zip,text/plain,text/markdown,text/html,image/png,image/jpeg,image/webp,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        @change="onFileChange"
      />
      <input v-model.trim="form.title" placeholder="文档标题（留空则用文件名）" />
      <input v-model.trim="form.category" list="knowledge-categories" placeholder="分类（如：急救 / 装备 / 天气）" />
      <datalist id="knowledge-categories">
        <option v-for="c in categoryOptions" :key="c" :value="c" />
      </datalist>
      <button class="primary-btn" :disabled="uploading" @click="upload">
        {{ uploading ? '上传解析中...' : '上传并入库' }}
      </button>
    </div>
    <p v-if="uploadMessage" :class="['alert', uploadOk ? 'ok' : 'error']">{{ uploadMessage }}</p>
  </section>

  <section class="panel">
    <div class="panel-head">
      <div>
        <h2>混合检索测试</h2>
        <p>dense 语义向量 + BM25 全文检索，RRF 融合排序</p>
      </div>
    </div>
    <div class="filters search-filters">
      <input
        v-model.trim="searchForm.query"
        class="search-input"
        placeholder="输入问题，如：扭伤怎么处理"
        @keyup.enter="search"
      />
      <input
        v-model.trim="searchForm.category"
        class="category-input"
        list="knowledge-categories"
        placeholder="分类过滤（可选）"
        @keyup.enter="search"
      />
      <button :disabled="searching" @click="search">{{ searching ? '检索中...' : '检索' }}</button>
    </div>
    <p v-if="searchError" class="alert error">{{ searchError }}</p>
    <p v-else-if="searched && !hits.length" class="alert">
      未命中任何切片，请确认文档状态为“已就绪”，或换一种问法再试。
    </p>
    <ol v-if="hits.length" class="hit-list">
      <li v-for="(hit, index) in hits" :key="hit.chunkId" class="hit-card">
        <div class="hit-head">
          <span class="hit-rank">{{ index + 1 }}</span>
          <strong class="hit-title">{{ hit.title || '未命名文档' }}</strong>
          <span v-if="hit.category" class="tag">{{ hit.category }}</span>
          <span class="tag muted">切片 #{{ hit.chunkId }}</span>
          <span class="hit-score">score {{ formatScore(hit.score) }}</span>
        </div>
        <p class="hit-content">{{ hit.content }}</p>
      </li>
    </ol>
  </section>
</template>

<script setup>
import { computed, onMounted, reactive, ref, watch } from 'vue'
import { api } from '../api/admin'
import DataTable from '../components/DataTable.vue'

const MAX_FILE_SIZE = 100 * 1024 * 1024
const PAGE_SIZE = 8
const ALLOWED_EXTENSIONS = ['pdf', 'epub', 'txt', 'md', 'markdown', 'html', 'htm', 'docx', 'png', 'jpg', 'jpeg', 'webp']
const categoryOptions = ['急救', '装备', '天气', '路线', '求生技巧']

const columns = [
  { key: 'id', label: 'ID' },
  { key: 'title', label: '标题' },
  { key: 'category', label: '分类' },
  { key: 'file', label: '文件' },
  { key: 'chunkCount', label: '切片数' },
  { key: 'status', label: '状态 / 失败原因' },
  { key: 'createdAt', label: '上传时间' }
]

const docs = ref([])
const loading = ref(false)
const listError = ref('')
const keyword = ref('')
const page = ref(1)

const filteredDocs = computed(() => {
  const kw = keyword.value.toLowerCase()
  if (!kw) return docs.value
  return docs.value.filter((doc) =>
    [doc.title, doc.category, doc.fileName]
      .filter(Boolean)
      .some((value) => String(value).toLowerCase().includes(kw))
  )
})

const pagedRows = computed(() => {
  const start = (page.value - 1) * PAGE_SIZE
  return filteredDocs.value.slice(start, start + PAGE_SIZE)
})

watch(keyword, () => {
  page.value = 1
})

function clampPage() {
  const maxPage = Math.max(1, Math.ceil(filteredDocs.value.length / PAGE_SIZE))
  if (page.value > maxPage) page.value = maxPage
}

async function load() {
  loading.value = true
  listError.value = ''
  try {
    docs.value = (await api.knowledgeDocs()) || []
    clampPage()
  } catch (e) {
    listError.value = e.message || '加载文档列表失败'
  } finally {
    loading.value = false
  }
}

function setPage(next) {
  page.value = next
}

/* ---------- 上传 ---------- */
const fileInput = ref(null)
const form = reactive({ file: null, title: '', category: '' })
const uploading = ref(false)
const uploadMessage = ref('')
const uploadOk = ref(false)

function onFileChange(event) {
  const file = event.target.files && event.target.files[0] ? event.target.files[0] : null
  uploadMessage.value = ''
  if (file) {
    const ext = (file.name.split('.').pop() || '').toLowerCase()
    if (!ALLOWED_EXTENSIONS.includes(ext)) {
      uploadOk.value = false
      uploadMessage.value = `暂不支持 .${ext || '该'} 格式，目前支持 PDF、EPUB、TXT、MD、HTML、DOCX 和图片（PNG / JPG / WebP）`
      form.file = null
      event.target.value = ''
      return
    }
  }
  form.file = file
}

async function upload() {
  if (!form.file) {
    uploadOk.value = false
    uploadMessage.value = '请先选择要上传的 PDF 文件'
    return
  }
  if (form.file.size > MAX_FILE_SIZE) {
    uploadOk.value = false
    uploadMessage.value = '文件不能超过 100MB'
    return
  }
  const formData = new FormData()
  formData.append('file', form.file)
  if (form.title) formData.append('title', form.title)
  if (form.category) formData.append('category', form.category)

  uploading.value = true
  uploadMessage.value = ''
  try {
    const doc = await api.uploadKnowledgeDoc(formData)
    uploadOk.value = true
    uploadMessage.value = `上传成功：《${doc.title}》已切分为 ${doc.chunkCount} 个片段并写入向量库`
    form.file = null
    form.title = ''
    keyword.value = ''
    if (fileInput.value) fileInput.value.value = ''
    page.value = 1
    await load()
  } catch (e) {
    uploadOk.value = false
    uploadMessage.value = e.message || '上传失败'
    // 失败记录也会写入文档列表（状态 FAILED），刷新展示失败原因
    await load()
  } finally {
    uploading.value = false
  }
}

/* ---------- 删除 ---------- */
async function remove(row) {
  if (!window.confirm(`确定删除《${row.title}》？\n将同时删除 Milvus 中的向量切片和已上传的 PDF 文件。`)) return
  listError.value = ''
  try {
    await api.deleteKnowledgeDoc(row.id)
    await load()
  } catch (e) {
    listError.value = e.message || '删除失败'
  }
}

/* ---------- 检索测试 ---------- */
const searchForm = reactive({ query: '', category: '' })
const hits = ref([])
const searching = ref(false)
const searched = ref(false)
const searchError = ref('')

async function search() {
  if (!searchForm.query) {
    searchError.value = '请输入要检索的问题'
    return
  }
  searching.value = true
  searchError.value = ''
  try {
    hits.value = (await api.searchKnowledge({ query: searchForm.query, category: searchForm.category })) || []
    searched.value = true
  } catch (e) {
    searchError.value = e.message || '检索失败'
  } finally {
    searching.value = false
  }
}

/* ---------- 格式化 ---------- */
const STATUS_TEXT = { READY: '已就绪', PROCESSING: '处理中', FAILED: '失败' }

function statusLabel(status) {
  return STATUS_TEXT[status] || status || '-'
}

function statusClass(status) {
  if (status === 'READY') return 'ok'
  if (status === 'FAILED') return 'danger'
  return 'warn'
}

function formatSize(bytes) {
  if (bytes === null || bytes === undefined) return '-'
  if (bytes < 1024) return `${bytes} B`
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`
  return `${(bytes / 1024 / 1024).toFixed(2)} MB`
}

function formatTime(value) {
  return value ? String(value).replace('T', ' ').slice(0, 16) : '-'
}

function formatScore(value) {
  if (value === null || value === undefined) return '-'
  return Number(value).toFixed(4)
}

onMounted(load)
</script>

<style scoped>
:deep(th),
:deep(td) {
  padding-left: 9px;
  padding-right: 9px;
}

.doc-title {
  display: inline-block;
  max-width: 150px;
  overflow: hidden;
  text-overflow: ellipsis;
  vertical-align: middle;
  font-weight: 700;
}

.file-cell {
  display: inline-flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 2px;
  max-width: 140px;
  vertical-align: middle;
}

.doc-file {
  display: block;
  max-width: 140px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.file-size {
  color: #6b7280;
  font-size: 12px;
  font-weight: 700;
}

.status-cell {
  display: inline-flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 4px;
  max-width: 160px;
  vertical-align: middle;
}

.error-text {
  display: block;
  max-width: 160px;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  color: #b91c1c;
  font-weight: 700;
  font-size: 12px;
}

.upload-grid {
  display: grid;
  grid-template-columns: minmax(0, 1.4fr) minmax(0, 1fr) minmax(0, 1fr) auto;
  gap: 10px;
  align-items: center;
}

.upload-grid input {
  width: 100%;
  min-width: 0;
}

.upload-grid input[type='file'] {
  height: 34px;
  padding: 4px 8px;
  background: #f8fafc;
  line-height: 24px;
}

.upload-grid input[type='file']::file-selector-button {
  height: 24px;
  margin-right: 8px;
  border: 1px solid #d7dde5;
  border-radius: 5px;
  background: #fff;
  color: #1f2937;
  padding: 0 8px;
  font: inherit;
  font-weight: 700;
  cursor: pointer;
}

.primary-btn {
  background: #ff5127;
  color: #fff;
  border-color: #ff5127;
  padding: 0 16px;
  white-space: nowrap;
}

.primary-btn:hover {
  border-color: #d9431f;
  background: #f04a22;
}

.alert {
  margin: 12px 0 0;
  padding: 9px 12px;
  border: 1px solid #e5e7eb;
  border-radius: 6px;
  background: #f8fafc;
  color: #475569;
  font-size: 13px;
  font-weight: 700;
}

.alert.ok {
  border-color: #bbf7d0;
  background: #f0fdf4;
  color: #166534;
}

.alert.error {
  border-color: #fecaca;
  background: #fef2f2;
  color: #b91c1c;
}

.list-alert {
  margin: 0 0 14px;
}

.search-filters {
  flex-wrap: wrap;
}

.search-input {
  width: 340px;
}

.category-input {
  width: 180px;
}

.hit-list {
  margin: 14px 0 0;
  padding: 0;
  list-style: none;
  display: grid;
  gap: 10px;
}

.hit-card {
  border: 1px solid #edf0f3;
  border-radius: 6px;
  padding: 12px 14px;
  background: #fff;
}

.hit-head {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}

.hit-rank {
  width: 22px;
  height: 22px;
  display: inline-grid;
  place-items: center;
  border-radius: 999px;
  background: #111827;
  color: #fff;
  font-size: 12px;
  font-weight: 900;
}

.hit-title {
  font-size: 14px;
}

.hit-score {
  margin-left: auto;
  color: #6b7280;
  font-size: 12px;
  font-weight: 800;
}

.hit-content {
  margin: 10px 0 0;
  padding-top: 10px;
  border-top: 1px dashed #edf0f3;
  white-space: pre-wrap;
  word-break: break-word;
  line-height: 1.75;
  color: #374151;
  font-size: 13px;
}
</style>
