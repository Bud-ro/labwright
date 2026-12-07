package body Lw.Container_Determined is

   procedure Word_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Value : U32) is null;

   procedure Dev_Agree (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   is null;

   procedure Source_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Src : Byte_Array; From : Big; Len : Big) is null;

   procedure Zero_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Len : Big) is null;

   procedure Copy_Agree (B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big; Len : Big) is null;

   procedure Optional_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; V : U32; B1 : Byte_Array; B2 : Byte_Array; At_Offset : Big)
   is
   begin
      if V /= None then
         Dev_Agree (Devs, Pool, V, B1, B2, At_Offset);
      else
         Word_Agree (B1, B2, At_Offset, 0);
      end if;
   end Optional_Agree;

   procedure Match_Same (Devs : Deviation_Array; R : Deviation_Rule; Row : Big; V1 : U32; V2 : U32) is null;

   procedure Files_Same (Devs : Deviation_Array; Pool : Byte_Array; Files1 : File_Devs; Files2 : File_Devs) is
   begin
      pragma Assert (Files_Indexed (Devs, Pool, Files1));
      for R in File_Rule loop
         Match_Same (Devs, R, 0, Files1 (R), Files2 (R));
         pragma Loop_Invariant (for all Q in File_Rule'First .. R => Files1 (Q) = Files2 (Q));
      end loop;
   end Files_Same;

   procedure Rows_Same (Devs : Deviation_Array; Pool : Byte_Array; R : Deviation_Rule; I1 : U32_Array; I2 : U32_Array; N : Big)
   is
   begin
      pragma Assert (Rows_Indexed (Devs, Pool, R, I1, N));
      for S in 0 .. N - 1 loop
         Match_Same (Devs, R, S, I1 (S), I2 (S));
         pragma Loop_Invariant (for all Q in 0 .. S => I1 (Q) = I2 (Q));
      end loop;
   end Rows_Same;

   procedure Orders_Same (Sections : Section_Array; O1 : U32_Array; O2 : U32_Array) is
   begin
      for K in 0 .. Big (Sections'Length) - 1 loop
         pragma Assert (Big (Sections (Big (O1 (K))).Data_Order) = K);
         pragma Assert (Big (O2 (Big (Sections (Big (O1 (K))).Data_Order))) = Big (O1 (K)));
         pragma Loop_Invariant (for all J in 0 .. K => O1 (J) = O2 (J));
      end loop;
   end Orders_Same;

   procedure Names_Same (Sections : Section_Array; B1 : U32_Array; N1 : Big; B2 : U32_Array; N2 : Big) is
   begin
      if N1 < N2 then
         pragma Assert (Big (Sections (Big (B2 (N1))).Name_Order) = N1);
         pragma Assert (Sections (Big (B2 (N1))).Name_Order /= None);
      end if;
      if N2 < N1 then
         pragma Assert (Big (Sections (Big (B1 (N2))).Name_Order) = N2);
         pragma Assert (Sections (Big (B1 (N2))).Name_Order /= None);
      end if;
      pragma Assert (N1 = N2);
      for K in 0 .. N1 - 1 loop
         pragma Assert (Big (Sections (Big (B1 (K))).Name_Order) = K);
         pragma Assert (Big (B2 (Big (Sections (Big (B1 (K))).Name_Order))) = Big (B1 (K)));
         pragma Loop_Invariant (for all J in 0 .. K => B1 (J) = B2 (J));
      end loop;
   end Names_Same;

   procedure Chain_Same
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      O1       : U32_Array;
      O2       : U32_Array;
      Gap1     : U32_Array;
      Gap2     : U32_Array;
      SR1      : U32_Array;
      SR2      : U32_Array;
      Lens1    : U32_Array;
      Lens2    : U32_Array;
      Lead     : Big;
      Info1    : Big;
      Info2    : Big)
   is
      N : constant Big := Sections'Length;
   begin
      pragma Assert (Data_Chain (Sections, Devs, O1, Gap1, SR1, Lens1, Lead, Info1));
      for K in 0 .. N - 1 loop
         if K > 0 then
            pragma Assert
              (Start_Of (SR1, Big (O1 (K)))
               = End_Of (SR1, Lens1, Big (O1 (K - 1))) + Gap_Of (Devs, Gap1, SR1, Lens1, Big (O1 (K - 1))));
            pragma Assert
              (Start_Of (SR2, Big (O2 (K)))
               = End_Of (SR2, Lens2, Big (O2 (K - 1))) + Gap_Of (Devs, Gap2, SR2, Lens2, Big (O2 (K - 1))));
            pragma Assert
              (End_Of (SR1, Lens1, Big (O1 (K - 1))) = End_Of (SR2, Lens2, Big (O2 (K - 1))));
         end if;
         pragma Loop_Invariant (for all J in 0 .. K => SR1 (Big (O1 (J))) = SR2 (Big (O1 (J))));
      end loop;
      if N > 0 then
         pragma Assert
           (Info1 = End_Of (SR1, Lens1, Big (O1 (N - 1))) + Gap_Of (Devs, Gap1, SR1, Lens1, Big (O1 (N - 1))));
         pragma Assert
           (Info2 = End_Of (SR2, Lens2, Big (O2 (N - 1))) + Gap_Of (Devs, Gap2, SR2, Lens2, Big (O2 (N - 1))));
      end if;
      for R in 0 .. N - 1 loop
         pragma Assert (Big (O1 (Big (Sections (R).Data_Order))) = R);
         pragma Loop_Invariant (for all Q in 0 .. R => SR1 (Q) = SR2 (Q));
      end loop;
   end Chain_Same;

   procedure Offsets_Same
     (Sections : Section_Array;
      B1       : U32_Array;
      B2       : U32_Array;
      Named    : Big;
      Off1     : U32_Array;
      Off2     : U32_Array;
      Len1     : Big;
      Len2     : Big)
   is
   begin
      for K in 0 .. Named - 1 loop
         if K > 0 then
            pragma Assert
              (Big (Off1 (Big (B1 (K))))
               = Big (Off1 (Big (B1 (K - 1)))) + 1 + Name_Len (Sections, Big (B1 (K - 1))));
            pragma Assert
              (Big (Off2 (Big (B2 (K))))
               = Big (Off2 (Big (B2 (K - 1)))) + 1 + Name_Len (Sections, Big (B2 (K - 1))));
         end if;
         pragma Loop_Invariant (for all J in 0 .. K => Off1 (Big (B1 (J))) = Off2 (Big (B1 (J))));
      end loop;
      if Named > 0 then
         pragma Assert
           (Len1 = Big (Off1 (Big (B1 (Named - 1)))) + 1 + Name_Len (Sections, Big (B1 (Named - 1))));
         pragma Assert
           (Len2 = Big (Off2 (Big (B2 (Named - 1)))) + 1 + Name_Len (Sections, Big (B2 (Named - 1))));
      end if;
      for R in Sections'Range loop
         if Sections (R).Name_Order /= None then
            pragma Assert (Big (B1 (Big (Sections (R).Name_Order))) = R);
         end if;
         pragma Loop_Invariant (for all Q in 0 .. R => Off1 (Q) = Off2 (Q));
      end loop;
   end Offsets_Same;

   procedure Step_Same (Sections : Section_Array; F1 : U32_Array; N1 : Big; F2 : U32_Array; N2 : Big; M : Big) is
      Y1 : constant Big := Big (F1 (M + 1));
      Y2 : constant Big := Big (F2 (M + 1));
   begin
      if Y1 < Y2 and then M + 1 < N1 then
         pragma Assert (Sections (Y1).Tag /= Sections (Y1 - 1).Tag);
         pragma Assert (Y1 in Big (F2 (M)) + 1 .. Big (F2 (M + 1)) - 1);
         pragma Assert (Sections (Y1).Tag = Sections (Y1 - 1).Tag);
      end if;
      if Y2 < Y1 and then M + 1 < N2 then
         pragma Assert (Sections (Y2).Tag /= Sections (Y2 - 1).Tag);
         pragma Assert (Y2 in Big (F1 (M)) + 1 .. Big (F1 (M + 1)) - 1);
         pragma Assert (Sections (Y2).Tag = Sections (Y2 - 1).Tag);
      end if;
   end Step_Same;

   procedure Blocks_Same (Sections : Section_Array; F1 : U32_Array; N1 : Big; F2 : U32_Array; N2 : Big) is
      M : Big := 0;
   begin
      while M < N1 and then M < N2 loop
         pragma Loop_Invariant (M in 0 .. N1 and then M <= N2 and then (for all Bk in 0 .. M => F1 (Bk) = F2 (Bk)));
         pragma Loop_Variant (Increases => M);
         Step_Same (Sections, F1, N1, F2, N2, M);
         M := M + 1;
      end loop;
      if M = N1 and then M < N2 then
         pragma Assert (Big (F2 (M)) = Sections'Length);
         pragma Assert (F2 (M) < F2 (M + 1));
      end if;
      if M = N2 and then M < N1 then
         pragma Assert (Big (F1 (M)) = Sections'Length);
         pragma Assert (F1 (M) < F1 (M + 1));
      end if;
   end Blocks_Same;

   procedure Layout_Same
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files1   : File_Devs;
      Gap1     : U32_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      Order1   : U32_Array;
      By_Name1 : U32_Array;
      Firsts1  : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      Off1     : U32_Array;
      F1       : Frame;
      Files2   : File_Devs;
      Gap2     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      Order2   : U32_Array;
      By_Name2 : U32_Array;
      Firsts2  : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Off2     : U32_Array;
      F2       : Frame)
   is
      N : constant Big := Sections'Length;
   begin
      Files_Same (Devs, Pool, Files1, Files2);
      Rows_Same (Devs, Pool, Section_Gap, Gap1, Gap2, N);
      Rows_Same (Devs, Pool, Descriptor_Word8, W8_1, W8_2, N);
      Rows_Same (Devs, Pool, Descriptor_Word16, W16_1, W16_2, N);
      Orders_Same (Sections, Order1, Order2);
      Names_Same (Sections, By_Name1, F1.Named, By_Name2, F2.Named);
      Chain_Same (Sections, Devs, Order1, Order2, Gap1, Gap2, SR1, SR2, Lens1, Lens2, F1.Lead, F1.Info, F2.Info);
      Offsets_Same (Sections, By_Name1, By_Name2, F1.Named, Off1, Off2, F1.Names_Len, F2.Names_Len);
      Blocks_Same (Sections, Firsts1, F1.Blocks, Firsts2, F2.Blocks);
   end Layout_Same;

   procedure Header_Agree
     (File : Rows.File_Row; Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big;
      B1   : Byte_Array; B2 : Byte_Array)
   is
   begin
      pragma Assert (Header_Image (File, Devs, Pool, Files, F, N, B1));
      pragma Assert (Agree (B1, B2, 0, Magic'Length));
      pragma Assert (Agree (B1, B2, Format_At, Format_At + Be16_Size));
      Word_Agree (B1, B2, Kind_At, File.Kind);
      Word_Agree (B1, B2, Creator_At, File.Creator);
      Word_Agree (B1, B2, Info_Offset_At, U32 (F.Info));
      Word_Agree (B1, B2, Info_Size_At, U32 (Info_Size (F, N)));
      Word_Agree (B1, B2, Data_Offset_At, Data_Offset);
      if Files (Data_Size) /= None then
         pragma Assert (Dev_Len (Devs, Files (Data_Size)) = Word);
         Dev_Agree (Devs, Pool, Files (Data_Size), B1, B2, Data_Size_At);
      else
         Word_Agree (B1, B2, Data_Size_At, U32 (F.Info - Data_Offset));
      end if;
      pragma Assert (Agree (B1, B2, 0, Data_Offset));
      if Files (Data_Lead) /= None then
         Dev_Agree (Devs, Pool, Files (Data_Lead), B1, B2, Data_Offset);
      end if;
   end Header_Agree;

   procedure Body_Of
     (Sections : Section_Array; SR : U32_Array; Lens : U32_Array; Src : Byte_Array; Src_At : U32_Array; B : Byte_Array; R : Big)
   is null;

   procedure Section_Agree
     (Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      R        : Big;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
      S : constant Big := Start_Of (SR, R);
      E : constant Big := End_Of (SR, Lens, R);
   begin
      Word_Agree (B1, B2, S, Lens (R));
      Source_Agree (B1, B2, S + Word, Src, Big (Src_At (R)), Big (Lens (R)));
      if Gap (R) /= None then
         Dev_Agree (Devs, Pool, Gap (R), B1, B2, E);
      else
         Zero_Agree (B1, B2, E, Pad_Len (E));
      end if;
   end Section_Agree;

   procedure Data_Agree
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      Lead     : Big;
      Info     : Big;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
      N     : constant Big := Sections'Length;
      Lo    : constant Big := Data_Offset + Lead;
      Reach : Big := Lo;
      R     : Big;
   begin
      for K in 0 .. N - 1 loop
         R := Big (Order (K));
         pragma Assert (Start_Of (SR, R) = Reach);
         pragma Assert (Section_Image (Devs, Pool, Gap, SR, Lens, R, B1));
         pragma Assert (Section_Image (Devs, Pool, Gap, SR, Lens, R, B2));
         Body_Of (Sections, SR, Lens, Src, Src_At, B1, R);
         Body_Of (Sections, SR, Lens, Src, Src_At, B2, R);
         Section_Agree (Devs, Pool, Gap, SR, Lens, R, Src, Src_At, B1, B2);
         Reach := End_Of (SR, Lens, R) + Gap_Of (Devs, Gap, SR, Lens, R);
         pragma Loop_Invariant (Reach = Next_Of (Sections, Order, SR, Info, K));
         pragma Loop_Invariant (Reach in Lo .. B1'Length and then Reach <= B2'Length);
         pragma Loop_Invariant (Agree (B1, B2, Lo, Reach));
      end loop;
   end Data_Agree;

   procedure Info_Head_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
   begin
      pragma Assert (Info_Head_Image (Devs, Pool, Files, F, N, B1));
      if Files (Header_Copy) /= None then
         pragma Assert (Dev_Len (Devs, Files (Header_Copy)) = Container.Header_Len);
         Dev_Agree (Devs, Pool, Files (Header_Copy), B1, B2, F.Info);
      else
         Copy_Agree (B1, B2, F.Info, Container.Header_Len);
      end if;
      if Files (Reserved_Words) /= None then
         pragma Assert (Dev_Len (Devs, Files (Reserved_Words)) = Rules.Reserved_Len);
         Dev_Agree (Devs, Pool, Files (Reserved_Words), B1, B2, F.Info + Reserved_At);
      else
         Word_Agree (B1, B2, F.Info + Reserved_At, 0);
         Word_Agree (B1, B2, F.Info + Reserved_At + Word, 0);
         Word_Agree (B1, B2, F.Info + Reserved_At + 2 * Word, Reserved_Last_Value);
      end if;
      Word_Agree (B1, B2, F.Info + Block_List_Rel_At, Block_List);
      Word_Agree (B1, B2, F.Info + Name_Table_Rel_At, U32 (Names_Rel (F, N)));
      Word_Agree (B1, B2, F.Info + Block_List, U32 ((F.Blocks - 1) mod 2 ** 32));
   end Info_Head_Agree;

   procedure Entry_Words (Sections : Section_Array; Firsts : U32_Array; F : Frame; Bk : Big; B : Byte_Array) with
     Pre  => Sections'First = 0 and then Firsts'First = 0 and then B'First = 0 and then Framed (F, Sections'Length)
       and then Blocks_Of (Sections, Firsts, F.Blocks)
       and then Bk in 0 .. F.Blocks - 1 and then Entries_Image (Sections, Firsts, F, B)
       and then Firsts (Bk) < Firsts (Bk + 1) and then Big (Firsts (Bk + 1)) <= Sections'Length,
     Post => Word_Bytes (B, Entry_At (F, Bk) + Entry_Tag, Sections (Big (Firsts (Bk))).Tag)
       and then Word_Bytes (B, Entry_At (F, Bk) + Entry_Count_Minus1, Firsts (Bk + 1) - Firsts (Bk) - 1)
       and then Word_Bytes
                  (B, Entry_At (F, Bk) + Entry_Desc_Rel,
                   U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List))
   is
   begin
      null;
   end Entry_Words;

   procedure Entries_Agree (Sections : Section_Array; Firsts : U32_Array; F : Frame; B1 : Byte_Array; B2 : Byte_Array) is
   begin
      pragma Assert (Entries_Image (Sections, Firsts, F, B1));
      for Bk in 0 .. F.Blocks - 1 loop
         pragma Assert (Firsts (Bk) < Firsts (Bk + 1) and then Big (Firsts (Bk + 1)) <= Sections'Length);
         Entry_Words (Sections, Firsts, F, Bk, B1);
         Entry_Words (Sections, Firsts, F, Bk, B2);
         Word_Agree (B1, B2, Entry_At (F, Bk) + Entry_Tag, Sections (Big (Firsts (Bk))).Tag);
         Word_Agree (B1, B2, Entry_At (F, Bk) + Entry_Count_Minus1, Firsts (Bk + 1) - Firsts (Bk) - 1);
         Word_Agree
           (B1, B2, Entry_At (F, Bk) + Entry_Desc_Rel,
            U32 (Desc_Rel (F) + Descriptor_Size * Big (Firsts (Bk)) - Block_List));
         pragma Loop_Invariant (Agree (B1, B2, F.Info + Entries, Entry_At (F, Bk) + Entry_Size));
      end loop;
   end Entries_Agree;

   procedure Descriptors_Agree
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
   begin
      pragma Assert (Descriptors_Image (Sections, Devs, Pool, Word8, Word16, SR, Off, F, B1));
      for R in Sections'Range loop
         Word_Agree (B1, B2, Desc_At (F, R) + Descriptor_Id, U32'Mod (Sections (R).Id));
         Word_Agree (B1, B2, Desc_At (F, R) + Descriptor_Name_Offset, Off (R));
         Optional_Agree (Devs, Pool, Word8 (R), B1, B2, Desc_At (F, R) + Descriptor_Word8_At);
         Word_Agree (B1, B2, Desc_At (F, R) + Descriptor_Sec_Rel, SR (R));
         Optional_Agree (Devs, Pool, Word16 (R), B1, B2, Desc_At (F, R) + Descriptor_Word16_At);
         pragma Loop_Invariant (Agree (B1, B2, F.Info + Desc_Rel (F), Desc_At (F, R) + Descriptor_Size));
      end loop;
   end Descriptors_Agree;

   procedure Names_Agree
     (Sections : Section_Array; Pool : Byte_Array; By_Name : U32_Array; Off : U32_Array; F : Frame; B1 : Byte_Array; B2 : Byte_Array)
   is
      Lo : constant Big := F.Info + Names_Rel (F, Sections'Length);
      R  : Big;
   begin
      pragma Assert (Names_Image (Sections, Pool, By_Name, Off, F, B1));
      for K in 0 .. F.Named - 1 loop
         R := Big (By_Name (K));
         pragma Assert (Name_At (Sections, Off, F, R) = Lo + Big (Off (R)));
         pragma Assert (Agree (B1, B2, Lo + Big (Off (R)), Lo + Big (Off (R)) + 1));
         Source_Agree
           (B1, B2, Lo + Big (Off (R)) + 1, Pool, Big (Sections (R).Name.First), Name_Len (Sections, R));
         pragma Loop_Invariant
           (Agree (B1, B2, Lo, Lo + Next_Name (Sections, By_Name, Off, F.Named, F.Names_Len, K)));
      end loop;
   end Names_Agree;

   procedure Trailer_Agree
     (Devs : Deviation_Array; Pool : Byte_Array; Files : File_Devs; F : Frame; N : Big; B1 : Byte_Array; B2 : Byte_Array)
   is
   begin
      if Files (Trailing_Bytes) /= None then
         Dev_Agree (Devs, Pool, Files (Trailing_Bytes), B1, B2, F.Info + Info_Size (F, N));
      end if;
   end Trailer_Agree;

   procedure Image_Same
     (File     : Rows.File_Row;
      Sections : Section_Array;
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
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B1       : Byte_Array;
      B2       : Byte_Array)
   is
      N : constant Big := Sections'Length;
   begin
      Header_Agree (File, Devs, Pool, Files, F, N, B1, B2);
      Data_Agree (Sections, Devs, Pool, Order, Gap, SR, Lens, F.Lead, F.Info, Src, Src_At, B1, B2);
      Info_Head_Agree (Devs, Pool, Files, F, N, B1, B2);
      Entries_Agree (Sections, Firsts, F, B1, B2);
      Descriptors_Agree (Sections, Devs, Pool, Word8, Word16, SR, Off, F, B1, B2);
      Names_Agree (Sections, Pool, By_Name, Off, F, B1, B2);
      Trailer_Agree (Devs, Pool, Files, F, N, B1, B2);
      pragma Assert (Agree (B1, B2, 0, F.Info));
      pragma Assert (Agree (B1, B2, 0, F.Info + Desc_Rel (F)));
      pragma Assert (Agree (B1, B2, 0, F.Info + Info_Size (F, N)));
      pragma Assert (Agree (B1, B2, 0, Total (F, N)));
      pragma Assert (for all I in B1'Range => B1 (I) = B2 (I));
   end Image_Same;

   procedure Section_Transfer
     (Devs  : Deviation_Array;
      Pool  : Byte_Array;
      Gap1  : U32_Array;
      SR1   : U32_Array;
      Lens1 : U32_Array;
      Gap2  : U32_Array;
      SR2   : U32_Array;
      Lens2 : U32_Array;
      R     : Big;
      B     : Byte_Array)
   is
   begin
      pragma Assert (Section_Image (Devs, Pool, Gap2, SR2, Lens2, R, B) and then Gap1 (R) = Gap2 (R));
      pragma Assert (Start_Of (SR1, R) = Start_Of (SR2, R));
      pragma Assert (End_Of (SR1, Lens1, R) = End_Of (SR2, Lens2, R));
   end Section_Transfer;

   procedure Data_Transfer
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      O1       : U32_Array;
      Gap1     : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      O2       : U32_Array;
      Gap2     : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      B        : Byte_Array)
   is
   begin
      pragma Assert (Data_Image (Sections, Devs, Pool, O2, Gap2, SR2, Lens2, B));
      for K in 0 .. Big (Sections'Length) - 1 loop
         pragma Assert (O1 (K) = O2 (K));
         pragma Assert (Section_Image (Devs, Pool, Gap2, SR2, Lens2, Big (O2 (K)), B));
         Section_Transfer (Devs, Pool, Gap1, SR1, Lens1, Gap2, SR2, Lens2, Big (O1 (K)), B);
         pragma Loop_Invariant
           (for all J in 0 .. K => Section_Image (Devs, Pool, Gap1, SR1, Lens1, Big (O1 (J)), B));
      end loop;
   end Data_Transfer;

   procedure Entries_Transfer (Sections : Section_Array; F1 : U32_Array; F2 : U32_Array; F : Frame; B : Byte_Array) is null;

   procedure Descriptors_Transfer
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      SR1      : U32_Array;
      Off1     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      SR2      : U32_Array;
      Off2     : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is null;

   procedure Names_Transfer
     (Sections : Section_Array;
      Pool     : Byte_Array;
      By_Name1 : U32_Array;
      Off1     : U32_Array;
      By_Name2 : U32_Array;
      Off2     : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is null;

   procedure Bodies_Transfer
     (Sections : Section_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Src      : Byte_Array;
      Src_At   : U32_Array;
      B        : Byte_Array)
   is null;

   procedure Container_Determined
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Files1   : File_Devs;
      Gap1     : U32_Array;
      W8_1     : U32_Array;
      W16_1    : U32_Array;
      Order1   : U32_Array;
      By_Name1 : U32_Array;
      Firsts1  : U32_Array;
      SR1      : U32_Array;
      Lens1    : U32_Array;
      Off1     : U32_Array;
      F1       : Frame;
      B1       : Byte_Array;
      Files2   : File_Devs;
      Gap2     : U32_Array;
      W8_2     : U32_Array;
      W16_2    : U32_Array;
      Order2   : U32_Array;
      By_Name2 : U32_Array;
      Firsts2  : U32_Array;
      SR2      : U32_Array;
      Lens2    : U32_Array;
      Off2     : U32_Array;
      F2       : Frame;
      B2       : Byte_Array;
      Src      : Byte_Array;
      Src_At   : U32_Array)
   is
   begin
      Layout_Same
        (Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1, Files2,
         Gap2, W8_2, W16_2, Order2, By_Name2, Firsts2, SR2, Lens2, Off2, F2);
      Data_Transfer (Sections, Devs, Pool, Order1, Gap1, SR1, Lens1, Order2, Gap2, SR2, Lens2, B2);
      Entries_Transfer (Sections, Firsts1, Firsts2, F1, B2);
      Descriptors_Transfer (Sections, Devs, Pool, W8_1, W16_1, SR1, Off1, W8_2, W16_2, SR2, Off2, F1, B2);
      Names_Transfer (Sections, Pool, By_Name1, Off1, By_Name2, Off2, F1, B2);
      Bodies_Transfer (Sections, SR1, Lens1, SR2, Lens2, Src, Src_At, B2);
      pragma Assert
        (Container_Encodes
           (File, Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1, B2));
      Image_Same
        (File, Sections, Devs, Pool, Files1, Gap1, W8_1, W16_1, Order1, By_Name1, Firsts1, SR1, Lens1, Off1, F1, Src,
         Src_At, B1, B2);
   end Container_Determined;

end Lw.Container_Determined;
