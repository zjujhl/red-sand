// 打发布包和更新索引：pack 输出.zip 索引文件 源目录 文件…
package main

import (
	"fmt"
	"os"

	"redsand/installer/delta"
)

func main() {
	if len(os.Args) < 5 {
		fmt.Fprintln(os.Stderr, "用法：pack 输出.zip 索引文件 源目录 文件…")
		os.Exit(2)
	}
	x, err := delta.Pack(os.Args[1], os.Args[3], "RedSand", os.Args[4:])
	if err == nil {
		err = os.WriteFile(os.Args[2], x.Encode(), 0o644)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	n := 0
	for _, f := range x.Files {
		n += len(f.Chunks)
	}
	fmt.Printf("%s %d 字节，%d 块\n", x.Zip, x.Size, n)
}
