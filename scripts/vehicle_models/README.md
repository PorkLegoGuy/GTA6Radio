# Vice Radio 离线车型包

本目录只放转换脚本、候选名称和构建说明。模型包通过 GitHub Release 的附件分发。用户操作见[望尻相机指南](../../docs/WAINK_SCANNER_GUIDE.md)。

## 公开来源

| 原始材料 | 许可 | 处理方式 |
| --- | --- | --- |
| [Jordo23/vehicle-classifier](https://huggingface.co/Jordo23/vehicle-classifier) | 模型卡标注 MIT | EfficientNet-B4，380 × 380 RGB，内置归一化，FP16 权重。按原顺序保留 8,949 个类别 |
| [google/siglip-base-patch16-224](https://huggingface.co/google/siglip-base-patch16-224) | Apache 2.0 | 图像编码器采用 INT8 权重。文字编码器只在转换时使用，车型和背景向量均随包提供 |
| [abhionlyone/us-car-models-data](https://github.com/abhionlyone/us-car-models-data) | CC BY 4.0 | 按品牌和车型整理年份段，补充 extra-models.txt 中的车型。年份表示候选范围 |

具体修订号见 convert.py。两个包均由公开权重转换，不依赖其他应用的安装包或私有车型库。每包均附来源、变更和许可说明。

## 转换和校验

在 Apple Silicon Mac 上使用 Python 3.11。以下命令从仓库根目录执行，缓存和生成物留在仓库外。首次运行会下载模型源文件和车型表。

~~~sh
scripts_dir="$PWD/scripts/vehicle_models"
work_dir="$(mktemp -d)"
cd "$work_dir"
python3.11 -m venv .venv
.venv/bin/python -m pip install -r "$scripts_dir/requirements.txt"
.venv/bin/python "$scripts_dir/convert.py" both "$work_dir/dist"
.venv/bin/python "$scripts_dir/verify.py" "$work_dir/dist"
~~~

转换支持单独指定 classifier 或 encoder。文件头由 VRCAR1、换行、四字节大端 JSON 长度与 JSON 元数据组成。其后依次为 Core ML 包的清单、模型、权重。SigLIP 还包括车型向量和背景判断向量。subjects.txt 的前 12 行为车辆，其余 37 行为对照。应用在本机校验整个文件，编译后才替换已安装的版本。

Core ML 清单包含生成时分配的标识符，重新导出会改变文件摘要。已有校验通过的发布包可以直接复用。新包第一次校验如提示摘要不匹配，应核对来源、类别顺序和预测结果，再同步 OfflineVehicleModels.swift 中对应的 SHA-256，重跑 verify.py 并重建客户端。若更改模型接口或索引布局，应更新版本和迁移逻辑。

## 发版

将两个 .vrcar 文件、SHA256SUMS 和 MODEL-NOTICES.txt 与支持该摘要的 iOS 版本放在同一 GitHub Release。提交源码时不要加入生成物。发布前用真机检查双选导入、重新启动后的离线扫描、单包移除和错误包拒绝。Android 使用单独的轻量轮廓方案，无法导入 Core ML 文件。
