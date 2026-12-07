package Lw.Imports with
  Always_Terminates
is

   procedure Crc32 (Source : Byte_Array; From : Big; Count : Big; Result : out U32) with
     Import,
     Convention    => C,
     External_Name => "lw_shell_crc32",
     Global        => null,
     Pre           => Fits (Source'Length, From, Count);

end Lw.Imports;
