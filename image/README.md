# image — Lean 4 影像处理套件

纯命令行、无界面。支持 BMP（未压缩的 8 位调色盘与 24 位；灰阶调色盘保留单通道）、PNG（8 位，颜色类型 0/2/3/4/6，非交错）、JPEG（基线，8 位）与 PPM/PGM（P5/P6）。单通道输出写为 8 位灰阶 BMP 或 PNG。

## 编译（在 leanai 根目录执行）
    lake build Image imgtool

## 使用示例
    lake exe imgtool info photo.bmp
    lake exe imgtool gray photo.bmp gray.bmp
    lake exe imgtool blur photo.bmp blur.ppm
    lake exe imgtool otsu gray.bmp bw.bmp
    lake exe imgtool crop photo.bmp part.bmp 10 10 200 150
    lake exe imgtool hist photo.bmp
    lake exe imgtool median noisy.ppm clean.ppm 1
    lake exe imgtool bilateral noisy.ppm smooth.ppm 2 2 30
    lake exe imgtool canny photo.bmp edges.bmp 30 80
    lake exe imgtool hue photo.ppm shifted.ppm 120
    lake exe imgtool saturate photo.ppm vivid.ppm 150
    lake exe imgtool labl photo.bmp lightness.bmp
    lake exe imgtool pipe photo.bmp edges.bmp "gray" "blur" "canny 30 80"
    lake exe imgtool convert photo.png photo.bmp
    lake exe imgtool convert photo.bmp photo.png
    lake exe imgtool convert photo.png photo.jpg 90
    lake exe imgtool convert photo.jpg photo.ppm
    lake exe imgtool convert photo.png photo.jpg 95 444 prog
    lake exe imgtool convert photo.png photo.jpg 90 arith
    lake exe imgtool convert photo.png photo.jpg 90 cmyk
    lake exe imgtool convert photo.png photo.jpg 92 444 12bit

## 作为库使用
    import Image
    open ImgLib
    def demo : IO Unit := do
      let img ← loadImage "in.bmp"
      saveImage "out.bmp" (img.toGray.sobel)

## 目录
- `Image/Image.lean`      影像结构、像素访问、通用生成函数
- `Image/Ops.lean`        逐像素运算、几何变换、卷积、边缘、直方图、Otsu
- `Image/Filters.lean`    中值、双边、Canny 边缘检测
- `Image/Color.lean`      RGB/HSV/Lab 转换、色调与饱和度调整、Lab 亮度
- `Image/Codec/PNM.lean`  PPM/PGM 解析与编码
- `Image/IO.lean`         按扩展名读写
- `Image/Codec/Inflate.lean` DEFLATE / zlib 解压（固定与动态霍夫曼）
- `Image/Codec/Deflate.lean` DEFLATE / zlib 压缩（LZ77 + 固定 / 动态霍夫曼）、Adler-32
- `Image/Codec/PNG.lean`  PNG 读写、CRC-32、Adler-32、五种滤波
- `Image/Codec/Jpeg.lean`  JPEG 编解码（基线 DCT、YCbCr、4:2:0、标准霍夫曼表、重启间隔）
- `Image/Codec/JpegTables.lean` 由 libjpeg-turbo 源码生成的标准表（霍夫曼、量化、zigzag）
- `Image/Codec/JpegEnc.lean` 通用 JPEG 编码器（渐进式、12 位、CMYK、算术编码的入口）
- `Image/Codec/JpegArith.lean` 算术编码 QM 编解码器（依 libjpeg 的 jdarith.c / jcarith.c 移植）
- `Image/Codec/JpegArithTables.lean` 由 libjpeg 的 jaricom.c 生成的 Qe 状态表
- `Image/Codec/BMP.lean`  BMP 读取 (8/24 位) 与写入 (单通道写 8 位灰阶，多通道写 24 位)
- `Main.lean`              命令行入口与管线 (`pipe`)

## JPEG 说明
编码（`convert 输入 输出.jpg 质量 [选项...]`，质量 1..100）：
- 默认：基线（SOF0），8 位，YCbCr 4:2:0（`444` 改为 4:4:4），标准霍夫曼表
- `prog`：渐进式（SOF2），谱选择 + DC 逐次逼近，使用最佳化霍夫曼表（EOBRUN）
- `12bit`：12 位精度（SOF1，或与 `prog` 同用时为 SOF2），最佳化霍夫曼表
- `cmyk`：四分量 CMYK（Adobe APP14 标记，反相存储）
- `arith`：算术编码（SOF9，序列式，QM 编码器，DAC 默认条件）
- 选项可以组合，例如 `convert in.png out.jpg 95 444 prog`；`arith` 不可与 `prog` 同用

解码：
- 基线（SOF0）、扩展序列（SOF1）、渐进式（SOF2，多次扫描：DC/AC 首次与修正，EOBRUN）、算术序列式（SOF9，含 DAC）
- 8 位与 12 位样本（12 位在 IDCT 后缩放为 8 位输出）
- 灰阶；YCbCr 任意 1..4 采样因子；RGB（Adobe transform=0 或分量 ID 为 R/G/B）
- CMYK 与 YCCK（输出为 RGB，公式与 Pillow/libjpeg 一致：R = (255−C)(255−K)/255）
- 重启间隔（DRI）：基线与渐进式支持；算术编码暂不支持
- 色度 2×2 上采样采用与 libjpeg 相同的三角形滤波

验证：
- 与 libjpeg（Pillow 与 cjpeg/djpeg 2.1.5）比对：基线、渐进式、CMYK 的解码最大差 ≤ 3；灰阶与 4:4:4 最大差 ≤ 2
- 算术编码：我们的编码文件可被 libjpeg（Pillow）正确读取；libjpeg（cjpeg -arithmetic）生成的文件被我们正确解码，与 djpeg 的最大差为 2
- 渐进式编码的解码结果与基线逐像素一致（系数相同，只改变传输顺序）

限制：
- 渐进式编码只输出谱选择与 DC 逐次逼近；AC 逐次逼近（Ah>0）的编码尚未实作（解码端支持）
- 算术编码：渐进式（SOF10）与带重启间隔的版本尚未支持，遇到会明确报错
- 12 位：无法用 libjpeg（8 位版本）验证，目前只做自我往返与画质测试
- 不支持 12 位输出（Image 为 8 位），12 位解码结果会缩放到 8 位
- 不支持 CMYK 输出（输出为 RGB）、JPEG 无损模式与分层（hierarchical）模式

## 限制
- PNG 写入使用 LZ77 + 霍夫曼压缩（固定与动态两者取较小者；动态块码长受限于 15 位，码长表未做游程编码），压缩无效时退回 stored 块
- PNG 仅支持 8 位深度与非交错；读入时 Alpha 通道会被丢弃，调色盘会展开为 RGB
- PNG 不支持 16 位与交错（Adam7）
- 卷积与滤波采用边界复制填充，缩放为最近邻插值
- 8 位 BMP 若调色盘为灰阶（R=G=B）则保留单通道，否则展开为 RGB
- 双边滤波的 sigma 目前只接受整数参数，灰阶运算以 BT.601 / sRGB D65 为准
