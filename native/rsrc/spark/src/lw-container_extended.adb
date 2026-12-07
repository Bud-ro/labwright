with Lw.Container; use Lw.Container;

package body Lw.Container_Extended is

   procedure Match_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule;
      Row   : Big; V : U32)
   is
   begin
      pragma Assert (Last_Match (Devs1, R, Row, V));
      pragma Assert (Container_Rule (Code (R)));
      pragma Assert
        (for all D in Big (Devs1'Length) .. Big (Devs2'Length) - 1 => not Matches (Devs2, D, R, Row));
      pragma Assert (for all D in Devs1'Range => Matches (Devs2, D, R, Row) = Matches (Devs1, D, R, Row));
      pragma Assert (Extends (Devs1, Pool1, Devs2, Pool2));
      pragma Assert (V = None or else Big (V) < Devs1'Length);
      if V /= None then
         pragma Assert (Devs2 (Big (V)) = Devs1 (Big (V)));
      end if;
      pragma Assert (Dev_Len (Devs2, V) = Dev_Len (Devs1, V));
      pragma Assert (Dev_Fits (Devs2, Pool2, V));
   end Match_Extended;

   procedure Same_Extended (B : Byte_Array; At_Offset : Big; Pool1 : Byte_Array; Pool2 : Byte_Array; From : Big; Len : Big) is
   begin
      pragma Assert (Same (B, At_Offset, Pool1, From, Len));
      pragma Assert (for all I in 0 .. Len - 1 => Pool2 (From + I) = Pool1 (From + I));
   end Same_Extended;

   procedure Bytes_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; V : U32; B : Byte_Array;
      At_Offset : Big)
   is
   begin
      pragma Assert (Dev_Bytes (Devs1, Pool1, V, B, At_Offset) and then Extends (Devs1, Pool1, Devs2, Pool2));
      pragma Assert (Devs2 (Big (V)) = Devs1 (Big (V)));
      Same_Extended
        (B, At_Offset, Pool1, Pool2, Big (Devs1 (Big (V)).Content.First), Big (Devs1 (Big (V)).Content.Len));
      pragma Assert (Big (V) < Devs1'Length and then Big (V) < Devs2'Length);
      pragma Assert (Devs2 (Big (V)).Content.Len = Devs1 (Big (V)).Content.Len);
      pragma Assert (Dev_Len (Devs2, V) = Big (Devs2 (Big (V)).Content.Len));
      pragma Assert (Dev_Len (Devs1, V) = Big (Devs1 (Big (V)).Content.Len));
   end Bytes_Extended;

   procedure Rows_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; R : Deviation_Rule;
      Idx   : U32_Array; N : Big)
   is
   begin
      for S in 0 .. N - 1 loop
         Match_Extended (Devs1, Pool1, Devs2, Pool2, R, S, Idx (S));
         pragma Loop_Invariant
           (for all Q in 0 .. S =>
              Last_Match (Devs2, R, Q, Idx (Q)) and then Dev_Fits (Devs2, Pool2, Idx (Q))
              and then Dev_Sized (Devs2, R, Idx (Q)) and then Dev_Len (Devs2, Idx (Q)) = Dev_Len (Devs1, Idx (Q)));
      end loop;
   end Rows_Extended;

   procedure Files_Extended
     (Devs1 : Deviation_Array; Pool1 : Byte_Array; Devs2 : Deviation_Array; Pool2 : Byte_Array; Files : File_Devs)
   is
   begin
      for R in File_Rule loop
         Match_Extended (Devs1, Pool1, Devs2, Pool2, R, 0, Files (R));
         pragma Loop_Invariant
           (for all Q in File_Rule'First .. R =>
              Last_Match (Devs2, Q, 0, Files (Q)) and then Dev_Fits (Devs2, Pool2, Files (Q))
              and then Dev_Sized (Devs2, Q, Files (Q)) and then Dev_Len (Devs2, Files (Q)) = Dev_Len (Devs1, Files (Q)));
      end loop;
   end Files_Extended;

   procedure Data_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      SR       : U32_Array;
      Lens     : U32_Array;
      B        : Byte_Array)
   is
      R : Big;
   begin
      for K in 0 .. Big (Sections'Length) - 1 loop
         R := Big (Order (K));
         pragma Assert (R in Sections'Range);
         pragma Assert (Section_Image (Devs1, Pool1, Gap, SR, Lens, R, B));
         if Gap (R) /= None then
            Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Gap (R), B, End_Of (SR, Lens, R));
         end if;
         pragma Assert (Section_Image (Devs2, Pool2, Gap, SR, Lens, R, B));
         pragma Loop_Invariant
           (for all J in 0 .. K => Section_Image (Devs2, Pool2, Gap, SR, Lens, Big (Order (J)), B));
      end loop;
   end Data_Extended;

   procedure Descriptors_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      Word8    : U32_Array;
      Word16   : U32_Array;
      SR       : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is
   begin
      pragma Assert (Descriptors_Image (Sections, Devs1, Pool1, Word8, Word16, SR, Off, F, B));
      for Q in Sections'Range loop
         pragma Assert (Optional_Word (Devs1, Pool1, Word8 (Q), B, Desc_At (F, Q) + Descriptor_Word8_At));
         pragma Assert (Optional_Word (Devs1, Pool1, Word16 (Q), B, Desc_At (F, Q) + Descriptor_Word16_At));
         if Word8 (Q) /= None then
            Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Word8 (Q), B, Desc_At (F, Q) + Descriptor_Word8_At);
         end if;
         if Word16 (Q) /= None then
            Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Word16 (Q), B, Desc_At (F, Q) + Descriptor_Word16_At);
         end if;
         pragma Loop_Invariant
           (for all J in 0 .. Q =>
              Optional_Word (Devs2, Pool2, Word8 (J), B, Desc_At (F, J) + Descriptor_Word8_At)
              and then Optional_Word (Devs2, Pool2, Word16 (J), B, Desc_At (F, J) + Descriptor_Word16_At));
      end loop;
   end Descriptors_Extended;

   procedure Names_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
      By_Name  : U32_Array;
      Off      : U32_Array;
      F        : Frame;
      B        : Byte_Array)
   is
      R : Big;
   begin
      pragma Assert (Extends (Devs1, Pool1, Devs2, Pool2));
      for K in 0 .. F.Named - 1 loop
         R := Big (By_Name (K));
         Same_Extended
           (B, Name_At (Sections, Off, F, R) + 1, Pool1, Pool2, Big (Sections (R).Name.First), Name_Len (Sections, R));
         pragma Loop_Invariant
           (for all J in 0 .. K =>
              Fits (Pool2'Length, Big (Sections (Big (By_Name (J))).Name.First), Name_Len (Sections, Big (By_Name (J))))
              and then Same (B, Name_At (Sections, Off, F, Big (By_Name (J))) + 1, Pool2,
                             Big (Sections (Big (By_Name (J))).Name.First), Name_Len (Sections, Big (By_Name (J)))));
      end loop;
   end Names_Extended;

   procedure Header_Extended
     (File  : Rows.File_Row;
      Devs1 : Deviation_Array;
      Pool1 : Byte_Array;
      Devs2 : Deviation_Array;
      Pool2 : Byte_Array;
      Files : File_Devs;
      F     : Frame;
      N     : Big;
      B     : Byte_Array)
   is
   begin
      pragma Assert (Header_Image (File, Devs1, Pool1, Files, F, N, B));
      if Files (Data_Size) /= None then
         Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Files (Data_Size), B, Data_Size_At);
      end if;
      if Files (Data_Lead) /= None then
         Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Files (Data_Lead), B, Data_Offset);
      end if;
      if Files (Header_Copy) /= None then
         Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Files (Header_Copy), B, F.Info);
      end if;
      if Files (Reserved_Words) /= None then
         Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Files (Reserved_Words), B, F.Info + Reserved_At);
      end if;
      if Files (Trailing_Bytes) /= None then
         Bytes_Extended (Devs1, Pool1, Devs2, Pool2, Files (Trailing_Bytes), B, F.Info + Info_Size (F, N));
      end if;
   end Header_Extended;

   procedure Laid_Out_Extended
     (Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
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
      F        : Frame)
   is
      N : constant Big := Sections'Length;
   begin
      pragma Assert
        (Laid_Out (Sections, Devs1, Pool1, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F));
      Files_Extended (Devs1, Pool1, Devs2, Pool2, Files);
      Rows_Extended (Devs1, Pool1, Devs2, Pool2, Section_Gap, Gap, N);
      Rows_Extended (Devs1, Pool1, Devs2, Pool2, Descriptor_Word8, Word8, N);
      Rows_Extended (Devs1, Pool1, Devs2, Pool2, Descriptor_Word16, Word16, N);
      pragma Assert
        (for all Q in Sections'Range => Gap_Of (Devs2, Gap, SR, Lens, Q) = Gap_Of (Devs1, Gap, SR, Lens, Q));
      pragma Assert (Data_Chain (Sections, Devs2, Order, Gap, SR, Lens, F.Lead, F.Info));
   end Laid_Out_Extended;

   procedure Container_Extended
     (File     : Rows.File_Row;
      Sections : Section_Array;
      Devs1    : Deviation_Array;
      Pool1    : Byte_Array;
      Devs2    : Deviation_Array;
      Pool2    : Byte_Array;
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
      N : constant Big := Sections'Length;
   begin
      Laid_Out_Extended
        (Sections, Devs1, Pool1, Devs2, Pool2, Files, Gap, Word8, Word16, Order, By_Name, Firsts, SR, Lens, Off, F);
      Header_Extended (File, Devs1, Pool1, Devs2, Pool2, Files, F, N, B);
      Data_Extended (Sections, Devs1, Pool1, Devs2, Pool2, Order, Gap, SR, Lens, B);
      Descriptors_Extended (Sections, Devs1, Pool1, Devs2, Pool2, Word8, Word16, SR, Off, F, B);
      Names_Extended (Sections, Devs1, Pool1, Devs2, Pool2, By_Name, Off, F, B);
   end Container_Extended;

end Lw.Container_Extended;
