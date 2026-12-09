with Lw.Code_Pages;

package Lw.Imports with
  Always_Terminates
is

   procedure Crc32 (Source : Byte_Array; From : Big; Count : Big; Result : out U32) with
     Import,
     Convention    => C,
     External_Name => "lw_shell_crc32",
     Global        => null,
     Pre           => Fits (Source'Length, From, Count);

   Code_Page_Table : constant Lw.Code_Pages.Page_Table with
     Import,
     Convention    => C,
     External_Name => "lw_spark_code_page_table";

end Lw.Imports;
