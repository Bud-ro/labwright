package body Lw.Container_Relabel is

   procedure Data_Relabel
     (S1 : Section_Array; S2 : Section_Array; Devs : Deviation_Array; Pool : Byte_Array; Order : U32_Array; Gap : U32_Array;
      SR : U32_Array; Lens : U32_Array; Lead : Big; Info : Big; B : Byte_Array)
   is
   begin
      pragma Assert
        (for all K in 0 .. Big (S1'Length) - 1 =>
           Big (Order (K)) < S1'Length
           and then S2 (Big (Order (K))).Data_Order = S1 (Big (Order (K))).Data_Order);
      pragma Assert (Data_Inverse (S2, Order));
      pragma Assert (Data_Chain (S2, Devs, Order, Gap, SR, Lens, Lead, Info));
      pragma Assert (Data_Image (S2, Devs, Pool, Order, Gap, SR, Lens, B));
   end Data_Relabel;

   procedure Names_Relabel
     (S1 : Section_Array; S2 : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Off : U32_Array; F : Frame; B : Byte_Array)
   is
   begin
      pragma Assert
        (for all K in 0 .. F.Named - 1 =>
           Big (By_Name (K)) < S1'Length
           and then S2 (Big (By_Name (K))).Name_Order = S1 (Big (By_Name (K))).Name_Order
           and then S2 (Big (By_Name (K))).Name = S1 (Big (By_Name (K))).Name);
      pragma Assert (Name_Inverse (S2, By_Name, F.Named));
      pragma Assert
        (for all K in 0 .. F.Named - 1 =>
           Name_Len (S2, Big (By_Name (K))) = Name_Len (S1, Big (By_Name (K)))
           and then Name_At (S2, Off, F, Big (By_Name (K))) = Name_At (S1, Off, F, Big (By_Name (K))));
      pragma Assert (Names_Chain (S2, By_Name, Off, F.Named, F.Names_Len));
      pragma Assert (Names_Image (S2, Pool, By_Name, Off, F, B));
   end Names_Relabel;

   procedure Blocks_Relabel (S1 : Section_Array; S2 : Section_Array; Firsts : U32_Array; F : Frame; B : Byte_Array) is
   begin
      pragma Assert
        (for all Bk in 0 .. F.Blocks - 1 => Firsts (Bk) < Firsts (Bk + 1) and then Big (Firsts (Bk + 1)) <= S1'Length);
      pragma Assert
        (for all Bk in 0 .. F.Blocks - 1 =>
           Big (Firsts (Bk)) < Big (Firsts (Bk + 1)) and then Big (Firsts (Bk + 1)) <= S1'Length);
      pragma Assert (for all Bk in 0 .. F.Blocks - 1 => Big (Firsts (Bk)) < S1'Length);
      pragma Assert (for all Bk in 1 .. F.Blocks - 1 => Big (Firsts (Bk - 1)) < Big (Firsts (Bk)));
      pragma Assert (for all Bk in 1 .. F.Blocks - 1 => Big (Firsts (Bk)) - 1 in 0 .. Big (S1'Length) - 1);
      pragma Assert
        (for all Bk in 0 .. F.Blocks - 1 => S2 (Big (Firsts (Bk))).Tag = S1 (Big (Firsts (Bk))).Tag);
      pragma Assert
        (for all Bk in 1 .. F.Blocks - 1 => S2 (Big (Firsts (Bk)) - 1).Tag = S1 (Big (Firsts (Bk)) - 1).Tag);
      pragma Assert (Blocks_Of (S2, Firsts, F.Blocks));
      pragma Assert (Entries_Image (S2, Firsts, F, B));
   end Blocks_Relabel;

   procedure Descriptors_Relabel
     (S1 : Section_Array; S2 : Section_Array; Devs : Deviation_Array; Pool : Byte_Array; Word8 : U32_Array; Word16 : U32_Array;
      SR : U32_Array; Off : U32_Array; F : Frame; B : Byte_Array)
   is
      pragma Unreferenced (S1);
   begin
      pragma Assert (Descriptors_Image (S2, Devs, Pool, Word8, Word16, SR, Off, F, B));
   end Descriptors_Relabel;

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
   is
      pragma Unreferenced (File);
   begin
      Data_Relabel (S1, S2, Devs, Pool, Order, Gap, SR, Lens, F.Lead, F.Info, B);
      Names_Relabel (S1, S2, Pool, By_Name, Off, F, B);
      Blocks_Relabel (S1, S2, Firsts, F, B);
      Descriptors_Relabel (S1, S2, Devs, Pool, Word8, Word16, SR, Off, F, B);
      pragma Assert (Laid_Out (S2, Devs, Pool, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F));
   end Container_Relabel;

end Lw.Container_Relabel;
