with Lw.Rows;           use Lw.Rows;
with Lw.Rules;          use Lw.Rules;
with Lw.Octets;         use Lw.Octets;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Extended with
  Pure,
  Ghost,
  Always_Terminates
is

   function Container_Rule (Raw : U16) return Boolean is
     (Is_Rule (Raw)
      and then Of_Code (Raw) in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16);

   function Extends (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes) return Boolean is
     (Devs1'Length <= Devs2'Length and then Pool1'Length <= Pool2'Length
      and then (for all D in Devs1'Range => Devs2 (D) = Devs1 (D))
      and then (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => not Container_Rule (Devs2 (D).Rule))
      and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I)));

   procedure Match_Extended
     (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; R : Deviation_Rule;
      Row   : Big; V : U32)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2)
       and then R in File_Rule | Section_Gap | Descriptor_Word8 | Descriptor_Word16
       and then Last_Match (Devs1, R, Row, V) and then Dev_Fits (Devs1, Pool1, V) and then Dev_Sized (Devs1, R, V),
     Post => Last_Match (Devs2, R, Row, V) and then Dev_Fits (Devs2, Pool2, V) and then Dev_Sized (Devs2, R, V)
       and then Dev_Len (Devs2, V) = Dev_Len (Devs1, V);

   procedure Same_Extended (B : Bytes; At_Offset : Big; Pool1 : Bytes; Pool2 : Bytes; From : Big; Len : Big) with
     Pre  => Pool1'Length <= Pool2'Length and then (for all I in Pool1'Range => Pool2 (I) = Pool1 (I))
       and then Fits (Pool1'Length, From, Len) and then Fits (B'Length, At_Offset, Len)
       and then Same (B, At_Offset, Pool1, From, Len),
     Post => Fits (Pool2'Length, From, Len) and then Same (B, At_Offset, Pool2, From, Len);

   procedure Bytes_Extended
     (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; V : U32; B : Bytes;
      At_Offset : Big)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Dev_Bytes (Devs1, Pool1, V, B, At_Offset),
     Post => Dev_Bytes (Devs2, Pool2, V, B, At_Offset) and then Dev_Len (Devs2, V) = Dev_Len (Devs1, V);

   procedure Rows_Extended
     (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; R : Deviation_Rule;
      Idx   : Words; N : Big)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then R in Section_Gap | Descriptor_Word8 | Descriptor_Word16
       and then Rows_Indexed (Devs1, Pool1, R, Idx, N),
     Post => Rows_Indexed (Devs2, Pool2, R, Idx, N)
       and then (for all S in 0 .. N - 1 => Dev_Len (Devs2, Idx (S)) = Dev_Len (Devs1, Idx (S)));

   procedure Files_Extended (Devs1 : Deviation_Table; Pool1 : Bytes; Devs2 : Deviation_Table; Pool2 : Bytes; Files : File_Devs)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Files_Indexed (Devs1, Pool1, Files),
     Post => Files_Indexed (Devs2, Pool2, Files)
       and then (for all R in File_Rule => Dev_Len (Devs2, Files (R)) = Dev_Len (Devs1, Files (R)));

   procedure Data_Extended
     (Sections : Section_Table;
      Devs1    : Deviation_Table;
      Pool1    : Bytes;
      Devs2    : Deviation_Table;
      Pool2    : Bytes;
      Order    : Words;
      Gap      : Words;
      SR       : Words;
      Lens     : Words;
      B        : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Data_Ready (Sections, Order, Gap, SR, Lens)
       and then Data_Image (Sections, Devs1, Pool1, Order, Gap, SR, Lens, B),
     Post => Data_Image (Sections, Devs2, Pool2, Order, Gap, SR, Lens, B);

   procedure Descriptors_Extended
     (Sections : Section_Table;
      Devs1    : Deviation_Table;
      Pool1    : Bytes;
      Devs2    : Deviation_Table;
      Pool2    : Bytes;
      Word8    : Words;
      Word16   : Words;
      SR       : Words;
      Off      : Words;
      F        : Frame;
      B        : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Framed (F, Sections'Length)
       and then Sections'Length <= Word8'Length and then Sections'Length <= Word16'Length
       and then Sections'Length <= SR'Length and then Sections'Length <= Off'Length
       and then Descriptors_Image (Sections, Devs1, Pool1, Word8, Word16, SR, Off, F, B),
     Post => Descriptors_Image (Sections, Devs2, Pool2, Word8, Word16, SR, Off, F, B);

   procedure Names_Extended
     (Sections : Section_Table;
      Devs1    : Deviation_Table;
      Pool1    : Bytes;
      Devs2    : Deviation_Table;
      Pool2    : Bytes;
      By_Name  : Words;
      Off      : Words;
      F        : Frame;
      B        : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Framed (F, Sections'Length)
       and then Name_Inverse (Sections, By_Name, F.Named) and then Sections'Length <= Off'Length
       and then Names_Image (Sections, Pool1, By_Name, Off, F, B),
     Post => Names_Image (Sections, Pool2, By_Name, Off, F, B);

   procedure Header_Extended
     (File  : Rows.File_Row;
      Devs1 : Deviation_Table;
      Pool1 : Bytes;
      Devs2 : Deviation_Table;
      Pool2 : Bytes;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2) and then Framed (F, N)
       and then Header_Image (File, Devs1, Pool1, Files, F, N, B)
       and then Info_Head_Image (Devs1, Pool1, Files, F, N, B)
       and then Trailer_Image (Devs1, Pool1, Files, F, N, B),
     Post => Header_Image (File, Devs2, Pool2, Files, F, N, B)
       and then Info_Head_Image (Devs2, Pool2, Files, F, N, B)
       and then Trailer_Image (Devs2, Pool2, Files, F, N, B);

   procedure Laid_Out_Extended
     (Sections : Section_Table;
      Devs1    : Deviation_Table;
      Pool1    : Bytes;
      Devs2    : Deviation_Table;
      Pool2    : Bytes;
      Files    : File_Devs;
      Gap      : Words;
      Word8    : Words;
      Word16   : Words;
      Order    : Words;
      By_Name  : Words;
      Firsts   : Words;
      SR       : Words;
      Lens     : Words;
      Off      : Words;
      F        : Frame)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2)
       and then Laid_Out (Sections, Devs1, Pool1, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F),
     Post => Laid_Out (Sections, Devs2, Pool2, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F);

   procedure Container_Extended
     (File     : Rows.File_Row;
      Sections : Section_Table;
      Devs1    : Deviation_Table;
      Pool1    : Bytes;
      Devs2    : Deviation_Table;
      Pool2    : Bytes;
      Files    : File_Devs;
      Gap      : Words;
      Word8    : Words;
      Word16   : Words;
      Order    : Words;
      By_Name  : Words;
      Firsts   : Words;
      SR       : Words;
      Lens     : Words;
      Off      : Words;
      F        : Frame;
      B        : Bytes)
   with
     Pre  => Extends (Devs1, Pool1, Devs2, Pool2)
       and then Container_Encodes
                  (File, Sections, Devs1, Pool1, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B),
     Post => Container_Encodes
               (File, Sections, Devs2, Pool2, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B);

end Lw.Container_Extended;
