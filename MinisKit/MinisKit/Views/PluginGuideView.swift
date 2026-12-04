import SwiftUI

@MainActor
struct PluginGuideView: View {
    @Environment(\.dismiss) private var dismiss

    private let doc = """
    # 插件编写指南

    插件是一个 JSON 文件，里面定义一组「工具」。装上之后，模型就能像使用内置工具一样调用它们。

    ## 最小示例

    ```json
    {
      "name": "天气",
      "version": "1.0",
      "description": "查天气",
      "enabled": true,
      "tools": [
        {
          "name": "weather",
          "description": "查询城市天气",
          "params": { "city": "string: 城市名" },
          "required": ["city"],
          "script": "var r = httpGet('https://wttr.in/' + encodeURIComponent(args.city) + '?format=3'); return r;"
        }
      ]
    }
    ```

    ## 顶层字段

    | 字段 | 必填 | 说明 |
    |---|---|---|
    | name | ✅ | 插件名，显示在列表里 |
    | version | | 版本号，默认 1.0 |
    | author | | 作者 |
    | description | | 一句话说明 |
    | enabled | | 是否启用，默认 true |
    | tools | ✅ | 工具数组，至少一个 |

    ## 工具字段

    | 字段 | 必填 | 说明 |
    |---|---|---|
    | name | ✅ | 工具名，**全 App 内唯一**，只能用小写字母、数字、下划线 |
    | description | ✅ | 模型靠它判断什么时候该调用，写清楚用途 |
    | params | | 参数表，格式 "类型: 说明" |
    | required | | 必填参数名数组 |
    | script | ✅ | JavaScript 代码 |

    参数类型支持：`string`、`integer`、`number`、`boolean`。

    ## script 里能用的

    | 名称 | 说明 |
    |---|---|
    | `args` | 对象，参数都在里面，如 `args.city` |
    | `httpGet(url)` | 同步 GET，返回响应文本（30 秒超时） |
    | `httpPost(url, body, contentType)` | 同步 POST |
    | `toBase64(s)` / `fromBase64(s)` | 编解码 |
    | `console.log(s)` | 输出到控制台 |

    `script` 会被包在一个函数里执行，所以可以直接 `return` 结果。

    ## 例子：调用 JSON 接口

    ```json
    {
      "name": "my_ip",
      "description": "查公网 IP",
      "params": {},
      "required": [],
      "script": "var r = httpGet('https://api.ipify.org?format=json');\\nvar o = JSON.parse(r);\\nreturn 'IP: ' + o.ip;"
    }
    ```

    注意 JSON 里的换行要写成 `\\n`。

    ## 例子：带参数 + 错误处理

    ```json
    {
      "name": "search_repo",
      "description": "搜索 GitHub 仓库",
      "params": { "q": "string: 关键词" },
      "required": ["q"],
      "script": "var u = 'https://api.github.com/search/repositories?q=' + encodeURIComponent(args.q) + '&per_page=3';\\nvar r = httpGet(u);\\ntry {\\n  var d = JSON.parse(r);\\n  if (!d.items) return '没找到结果';\\n  return d.items.map(function(x){ return x.full_name + ' ★' + x.stargazers_count; }).join('\\\\n');\\n} catch(e) { return '解析失败: ' + e.message; }"
    }
    ```

    ## 注意事项

    1. **工具名不能和内置工具重名**（如 console_exec、fs_read、python_exec）。
    2. **脚本在 JavaScriptCore 沙盒里跑**，不能读写文件、不能调用系统 API，只能发网络请求。
    3. **插件能联网**——只装你自己写的或可信来源的插件。
    4. 返回值建议是纯文本，模型更容易理解。
    5. 单个脚本执行有超时保护，别写死循环。

    ## 调试

    装好后，在对话里说「用 xxx 工具查一下…」，如果报错，控制台会打印 `[plugin]` 开头的日志。
    """

    var body: some View {
        ScrollView {
            Text(doc)
                .font(.system(size: 13))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
        }
        .navigationTitle("插件指南")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("完成") { dismiss() }
            }
        }
    }
}
