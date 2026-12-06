with Lw.Rows;           use Lw.Rows;
with Lw.Container_Spec; use Lw.Container_Spec;

package Lw.Container_Relabel with
  Pure,
  Ghost,
  Always_Terminates
is

   function Layout_Kept (S1 : Section_Table; S2 : Section_Table) return Boolean is
     (S1'Length = S2'Length
      and then (for all R in S1'Range =>
                  S2 (R).Tag = S1 (R).Tag and then S2 (R).Id = S1 (R).Id and then S2 (R).Name = S1 (R).Name
                  and then S2 (R).Data_Order = S1 (R).Data_Order and then S2 (R).Name_Order = S1 (R).Name_Order));

   procedure Data_Relabel
     (S1 : Section_Table; S2 : Section_Table; Devs : Deviation_Table; Pool : Bytes; Order : Words; Gap : Words;
      SR : Words; Lens : Words; Lead : Big; Info : Big; B : Bytes)
   with
     Pre  => Layout_Kept (S1, S2) and then Data_Ready (S1, Order, Gap, SR, Lens)
       and then Data_Chain (S1, Devs, Order, Gap, SR, Lens, Lead, Info)
       and then Data_Image (S1, Devs, Pool, Order, Gap, SR, Lens, B),
     Post => Data_Ready (S2, Order, Gap, SR, Lens) and then Data_Chain (S2, Devs, Order, Gap, SR, Lens, Lead, Info)
       and then Data_Image (S2, Devs, Pool, Order, Gap, SR, Lens, B);

   procedure Names_Relabel
     (S1 : Section_Table; S2 : Section_Table; Pool : Bytes; By_Name : Words; Off : Words; F : Frame; B : Bytes)
   with
     Pre  => Layout_Kept (S1, S2) and then Framed (F, S1'Length) and then Name_Inverse (S1, By_Name, F.Named)
       and then S1'Length <= Off'Length and then Names_Chain (S1, By_Name, Off, F.Named, F.Names_Len)
       and then Names_Image (S1, Pool, By_Name, Off, F, B),
     Post => Name_Inverse (S2, By_Name, F.Named) and then Names_Chain (S2, By_Name, Off, F.Named, F.Names_Len)
       and then Names_Image (S2, Pool, By_Name, Off, F, B);

   procedure Blocks_Relabel (S1 : Section_Table; S2 : Section_Table; Firsts : Words; F : Frame; B : Bytes) with
     Pre  => Layout_Kept (S1, S2) and then Framed (F, S1'Length) and then Blocks_Of (S1, Firsts, F.Blocks)
       and then Entries_Image (S1, Firsts, F, B),
     Post => Blocks_Of (S2, Firsts, F.Blocks) and then Entries_Image (S2, Firsts, F, B);

   procedure Descriptors_Relabel
     (S1 : Section_Table; S2 : Section_Table; Devs : Deviation_Table; Pool : Bytes; Word8 : Words; Word16 : Words;
      SR : Words; Off : Words; F : Frame; B : Bytes)
   with
     Pre  => Layout_Kept (S1, S2) and then Framed (F, S1'Length) and then S1'Length <= Word8'Length
       and then S1'Length <= Word16'Length and then S1'Length <= SR'Length and then S1'Length <= Off'Length
       and then Descriptors_Image (S1, Devs, Pool, Word8, Word16, SR, Off, F, B),
     Post => Descriptors_Image (S2, Devs, Pool, Word8, Word16, SR, Off, F, B);

   procedure Container_Relabel
     (File     : Rows.File_Row;
      S1       : Section_Table;
      S2       : Section_Table;
      Devs     : Deviation_Table;
      Pool     : Bytes;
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
     Pre  => Layout_Kept (S1, S2)
       and then Container_Encodes
                  (File, S1, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B),
     Post => Container_Encodes
               (File, S2, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F, B);

end Lw.Container_Relabel;
