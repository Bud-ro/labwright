with Lw.Octets;

package Lw.Zlib is

   Failed : constant := -1;
   Out_Of_Memory : constant := -2;

   procedure Inflate
     (Source        : Bytes;
      Source_At     : Offset;
      Source_Length : Offset;
      Target        : in out Bytes;
      Target_At     : Offset;
      Target_Length : Offset;
      Produced      : out I64)
   with
     Import,
     Convention    => C,
     External_Name => "lw_shim_inflate",
     Global        => null,
     Always_Terminates,
     Pre           => Octets.Fits (Source, Source_At, Source_Length) and then Octets.Fits (Target, Target_At, Target_Length);

   procedure Deflate
     (Source          : Bytes;
      Source_At       : Offset;
      Source_Length   : Offset;
      Target          : in out Bytes;
      Target_At       : Offset;
      Target_Capacity : Offset;
      Produced        : out I64)
   with
     Import,
     Convention    => C,
     External_Name => "lw_shim_deflate",
     Global        => null,
     Always_Terminates,
     Pre           =>
       Octets.Fits (Source, Source_At, Source_Length) and then Octets.Fits (Target, Target_At, Target_Capacity);

   function Deflate_Bound (Source_Length : Offset) return I64 with
     Import, Convention => C, External_Name => "lw_shim_deflate_bound", Global => null;

end Lw.Zlib;
