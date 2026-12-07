with Lw.Rows;           use Lw.Rows;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Relabel with
  Pure,
  Ghost,
  Always_Terminates
is

   function Layout_Kept (S1 : Section_Array; S2 : Section_Array) return Boolean is
     (S1'First = 0 and then S2'First = 0 and then S1'Length = S2'Length
      and then (for all R in S1'Range =>
                  S2 (R).Tag = S1 (R).Tag and then S2 (R).Id = S1 (R).Id and then S2 (R).Name = S1 (R).Name
                  and then S2 (R).Data_Order = S1 (R).Data_Order and then S2 (R).Name_Order = S1 (R).Name_Order));

   procedure Data_Relabel
     (S1 : Section_Array; S2 : Section_Array; Devs : Deviation_Array; Pool : Byte_Array; Order : U32_Array; Gap : U32_Array;
      SR : U32_Array; Lens : U32_Array; Lead : Big; Info : Big; B : Byte_Array)
   with
     Pre  => S1'First = 0 and then S2'First = 0 and then Devs'First = 0 and then Pool'First = 0
       and then Order'First = 0 and then Gap'First = 0 and then SR'First = 0 and then Lens'First = 0
       and then B'First = 0 and then Layout_Kept (S1, S2) and then Data_Ready (S1, Order, Gap, SR, Lens)
       and then Data_Chain (S1, Devs, Order, Gap, SR, Lens, Lead, Info)
       and then Data_Image (S1, Devs, Pool, Order, Gap, SR, Lens, B),
     Post => Data_Ready (S2, Order, Gap, SR, Lens) and then Data_Chain (S2, Devs, Order, Gap, SR, Lens, Lead, Info)
       and then Data_Image (S2, Devs, Pool, Order, Gap, SR, Lens, B);

   procedure Names_Relabel
     (S1 : Section_Array; S2 : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Off : U32_Array; F : Frame; B : Byte_Array)
   with
     Pre  => S1'First = 0 and then S2'First = 0 and then Pool'First = 0 and then By_Name'First = 0
       and then Off'First = 0 and then B'First = 0 and then Layout_Kept (S1, S2) and then Framed (F, S1'Length)
       and then Name_Inverse (S1, By_Name, F.Named)
       and then S1'Length <= Off'Length and then Names_Chain (S1, By_Name, Off, F.Named, F.Names_Len)
       and then Names_Image (S1, Pool, By_Name, Off, F, B),
     Post => Name_Inverse (S2, By_Name, F.Named) and then Names_Chain (S2, By_Name, Off, F.Named, F.Names_Len)
       and then Names_Image (S2, Pool, By_Name, Off, F, B);

   procedure Blocks_Relabel (S1 : Section_Array; S2 : Section_Array; Firsts : U32_Array; F : Frame; B : Byte_Array) with
     Pre  => S1'First = 0 and then S2'First = 0 and then Firsts'First = 0 and then B'First = 0
       and then Layout_Kept (S1, S2) and then Framed (F, S1'Length) and then Blocks_Of (S1, Firsts, F.Blocks)
       and then Entries_Image (S1, Firsts, F, B),
     Post => Blocks_Of (S2, Firsts, F.Blocks) and then Entries_Image (S2, Firsts, F, B);

   procedure Descriptors_Relabel
     (S1 : Section_Array; S2 : Section_Array; Devs : Deviation_Array; Pool : Byte_Array; Word8 : U32_Array; Word16 : U32_Array;
      SR : U32_Array; Off : U32_Array; F : Frame; B : Byte_Array)
   with
     Pre  => S2'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Word8'First = 0
       and then Word16'First = 0 and then SR'First = 0 and then Off'First = 0 and then B'First = 0
       and then Layout_Kept (S1, S2) and then Framed (F, S1'Length) and then S1'Length <= Word8'Length
       and then S1'Length <= Word16'Length and then S1'Length <= SR'Length and then S1'Length <= Off'Length
       and then Descriptors_Image (S1, Devs, Pool, Word8, Word16, SR, Off, F, B),
     Post => Descriptors_Image (S2, Devs, Pool, Word8, Word16, SR, Off, F, B);

   procedure Container_Relabel
     (File     : Rows.File_Row;
      S1       : Section_Array;
      S2       : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files    : File_Devs;
      Gap      : U32_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      Order    : U32_Array;
      By_Name  : U32_Array;
      Firsts   : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   with
     Pre  => S1'First = 0 and then S2'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then SR'First = 0 and then Lens'First = 0 and then Off'First = 0
       and then B'First = 0 and then Layout_Kept (S1, S2)
       and then Container_Encodes
                  (File, S1, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B),
     Post => Container_Encodes
               (File, S2, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B);

end Lw.Container_Relabel;
