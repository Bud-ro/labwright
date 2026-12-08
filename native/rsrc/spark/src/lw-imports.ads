package Lw.Imports with
  Always_Terminates
is

   procedure Crc32 (Source : Byte_Array; From : Big; Count : Big; Result : out U32) with
     Import,
     Convention    => C,
     External_Name => "lw_shell_crc32",
     Global        => null,
     Pre           => Fits (Source'Length, From, Count);

   procedure Inflate (Source : Byte_Array; Source_Len : Big; Into : out Byte_Array; Into_Len : Big; Ok : out U32) with
     Import,
     Convention    => C,
     External_Name => "lw_shell_inflate",
     Global        => null,
     Pre           => Source'Length = Source_Len and then Into'Length = Into_Len;

end Lw.Imports;
