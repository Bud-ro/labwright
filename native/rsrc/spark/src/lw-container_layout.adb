with Lw.Rules; use Lw.Rules;

package body Lw.Container_Layout is

   procedure Check_Fits
     (Devs : Deviation_Array; Pool : Byte_Array; R : Deviation_Rule; Idx : U32_Array; N : Big; Ok : in out Boolean)
   with
     Pre  => Devs'First = 0 and then Pool'First = 0 and then Idx'First = 0 and then N in 0 .. Idx'Length
       and then (for all S in 0 .. N - 1 => Last_Match (Devs, R, S, Idx (S))),
     Post => (if Ok then Ok'Old and then Rows_Indexed (Devs, Pool, R, Idx, N))
   is
   begin
      if not Ok then
         return;
      end if;
      for S in 0 .. N - 1 loop
         if not (Dev_Fits (Devs, Pool, Idx (S)) and then Dev_Sized (Devs, R, Idx (S))) then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant (for all Q in 0 .. S => Dev_Fits (Devs, Pool, Idx (Q)) and then Dev_Sized (Devs, R, Idx (Q)));
      end loop;
   end Check_Fits;

   procedure Index_Devs
     (Devs   : Deviation_Array;
      Pool   : Byte_Array;
      N      : Big;
      Files  : out File_Devs;
      Gap    : in out U32_Array;
      Word8  : in out U32_Array;
      Word16 : in out U32_Array;
      Ok     : out Boolean)
   is
      Dev : Deviation_Row;
      Row : Big;
   begin
      Files := [others => None];
      Ok := True;
      for R in 0 .. N - 1 loop
         Gap (R) := None;
         Word8 (R) := None;
         Word16 (R) := None;
         pragma Loop_Invariant (for all S in 0 .. R => Gap (S) = None and then Word8 (S) = None and then Word16 (S) = None);
      end loop;
      for D in Devs'Range loop
         Dev := Devs (D);
         Row := Big (Dev.Row);
         if Is_Rule (Dev.Rule) and then Of_Code (Dev.Rule) in Section_Gap | Descriptor_Word8 | Descriptor_Word16 then
            if Row >= N then
               Ok := False;
               return;
            end if;
            case Of_Code (Dev.Rule) is
               when Section_Gap => Gap (Row) := U32 (D);
               when Descriptor_Word8 => Word8 (Row) := U32 (D);
               when others => Word16 (Row) := U32 (D);
            end case;
         elsif Is_Rule (Dev.Rule) and then Of_Code (Dev.Rule) in File_Rule then
            Files (Of_Code (Dev.Rule)) := U32 (D);
         end if;
         pragma Loop_Invariant (for all R in File_Rule => Last_Match_Upto (Devs, R, 0, Files (R), D + 1));
         pragma Loop_Invariant (for all S in 0 .. N - 1 => Last_Match_Upto (Devs, Section_Gap, S, Gap (S), D + 1));
         pragma Loop_Invariant
           (for all S in 0 .. N - 1 => Last_Match_Upto (Devs, Descriptor_Word8, S, Word8 (S), D + 1));
         pragma Loop_Invariant
           (for all S in 0 .. N - 1 => Last_Match_Upto (Devs, Descriptor_Word16, S, Word16 (S), D + 1));
      end loop;
      for R in File_Rule loop
         if not (Dev_Fits (Devs, Pool, Files (R)) and then Dev_Sized (Devs, R, Files (R))) then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant
           (for all Q in File_Rule'First .. R => Dev_Fits (Devs, Pool, Files (Q)) and then Dev_Sized (Devs, Q, Files (Q)));
      end loop;
      Check_Fits (Devs, Pool, Section_Gap, Gap, N, Ok);
      Check_Fits (Devs, Pool, Descriptor_Word8, Word8, N, Ok);
      Check_Fits (Devs, Pool, Descriptor_Word16, Word16, N, Ok);
   end Index_Devs;

   procedure Data_Order_Of (Sections : Section_Array; Order : in out U32_Array; Ok : out Boolean) is
      N    : constant Big := Sections'Length;
      Slot : Big;
   begin
      Ok := True;
      for K in 0 .. N - 1 loop
         Order (K) := None;
         pragma Loop_Invariant (for all J in 0 .. K => Order (J) = None);
      end loop;
      for I in 0 .. N - 1 loop
         Slot := Big (Sections (I).Data_Order);
         if Slot >= N or else Order (Slot) /= None then
            Ok := False;
            return;
         end if;
         Order (Slot) := U32 (I);
         pragma Loop_Invariant
           (for all R in 0 .. I =>
              Big (Sections (R).Data_Order) < N and then Big (Order (Big (Sections (R).Data_Order))) = R);
         pragma Loop_Invariant
           (for all K in 0 .. N - 1 =>
              Order (K) = None or else (Big (Order (K)) <= I and then Big (Sections (Big (Order (K))).Data_Order) = K));
      end loop;
      for K in 0 .. N - 1 loop
         if Order (K) = None then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant (for all J in 0 .. K => Order (J) /= None);
      end loop;
   end Data_Order_Of;

   procedure Name_Order_Of (Sections : Section_Array; By_Name : in out U32_Array; Named : out Big; Ok : out Boolean) is
      N    : constant Big := Sections'Length;
      Slot : Big;
   begin
      Ok := True;
      Named := 0;
      for I in 0 .. N - 1 loop
         if Sections (I).Name_Order /= None then
            Named := Named + 1;
         end if;
         pragma Loop_Invariant (Named in 0 .. I + 1);
      end loop;
      for K in 0 .. N - 1 loop
         By_Name (K) := None;
         pragma Loop_Invariant (for all J in 0 .. K => By_Name (J) = None);
      end loop;
      for I in 0 .. N - 1 loop
         if Sections (I).Name_Order /= None then
            Slot := Big (Sections (I).Name_Order);
            if Slot >= Named or else By_Name (Slot) /= None then
               Ok := False;
               return;
            end if;
            By_Name (Slot) := U32 (I);
         end if;
         pragma Loop_Invariant
           (for all R in 0 .. I =>
              Sections (R).Name_Order = None
              or else (Big (Sections (R).Name_Order) < Named
                       and then Big (By_Name (Big (Sections (R).Name_Order))) = R));
         pragma Loop_Invariant
           (for all K in 0 .. N - 1 =>
              By_Name (K) = None
              or else (Big (By_Name (K)) <= I and then Big (Sections (Big (By_Name (K))).Name_Order) = K));
      end loop;
      for K in 0 .. Named - 1 loop
         if By_Name (K) = None then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant (for all J in 0 .. K => By_Name (J) /= None);
      end loop;
   end Name_Order_Of;

   procedure Name_Offsets_Of
     (Sections  : Section_Array;
      By_Name   : U32_Array;
      Named     : Big;
      Offsets   : in out U32_Array;
      Names_Len : out Big;
      Ok        : out Boolean)
   is
      N   : constant Big := Sections'Length;
      R   : Big;
      Len : Big;
   begin
      Ok := True;
      Names_Len := 0;
      for I in 0 .. N - 1 loop
         Offsets (I) := Container.Unnamed;
         pragma Loop_Invariant (for all J in 0 .. I => Offsets (J) = Container.Unnamed);
      end loop;
      for K in 0 .. Named - 1 loop
         R := Big (By_Name (K));
         Len := Name_Len (Sections, R);
         if Len > Max_Name or else Names_Len > U32_Last - 1 - Max_Name then
            Ok := False;
            return;
         end if;
         pragma Assert (Big (Sections (R).Name_Order) = K);
         pragma Assert (for all J in 0 .. K - 1 => Big (Sections (Big (By_Name (J))).Name_Order) = J);
         pragma Assert (for all J in 0 .. K - 1 => Big (By_Name (J)) /= R);
         Offsets (R) := U32 (Names_Len);
         Names_Len := Names_Len + 1 + Len;
         pragma Loop_Invariant (Names_Len in 1 .. U32_Last);
         pragma Loop_Invariant (Offsets (Big (By_Name (0))) = 0);
         pragma Loop_Invariant
           (for all I in 0 .. N - 1 =>
              (if Sections (I).Name_Order = None or else Big (Sections (I).Name_Order) > K then
                 Offsets (I) = Container.Unnamed));
         pragma Loop_Invariant
           (for all J in 0 .. K =>
              Name_Len (Sections, Big (By_Name (J))) <= Max_Name
              and then (if J = K then Names_Len else Big (Offsets (Big (By_Name (J + 1)))))
                       = Big (Offsets (Big (By_Name (J)))) + 1 + Name_Len (Sections, Big (By_Name (J))));
      end loop;
   end Name_Offsets_Of;

   procedure Chain_Data
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Order    : U32_Array;
      Gap      : U32_Array;
      Lens     : U32_Array;
      Lead     : Big;
      Sec_Rels : in out U32_Array;
      Info     : out Big;
      Ok       : out Boolean)
   is
      N   : constant Big := Sections'Length;
      Pos : Big := Container.Data_Offset + Lead;
      R   : Big;
      Old_Rels : U32_Array (Sec_Rels'Range) with Ghost;
   begin
      Ok := Pos <= U32_Last;
      Info := Pos;
      if not Ok then
         return;
      end if;
      for K in 0 .. N - 1 loop
         R := Big (Order (K));
         pragma Assert (Big (Sections (R).Data_Order) = K);
         pragma Assert (for all J in 0 .. K - 1 => Big (Sections (Big (Order (J))).Data_Order) = J);
         pragma Assert (for all J in 0 .. K - 1 => Big (Order (J)) /= R);
         Old_Rels := Sec_Rels;
         Sec_Rels (R) := U32 (Pos - Container.Data_Offset);
         pragma Assert (for all J in 0 .. K - 1 => Sec_Rels (Big (Order (J))) = Old_Rels (Big (Order (J))));
         pragma Assert
           (for all J in 0 .. K - 1 =>
              End_Of (Sec_Rels, Lens, Big (Order (J))) = End_Of (Old_Rels, Lens, Big (Order (J)))
              and then Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (J)))
                       = Gap_Of (Devs, Gap, Old_Rels, Lens, Big (Order (J))));
         pragma Assert
           (for all J in 0 .. K - 2 => Start_Of (Sec_Rels, Big (Order (J + 1))) = Start_Of (Old_Rels, Big (Order (J + 1))));
         pragma Assert (Start_Of (Sec_Rels, R) = Pos);
         pragma Assert
           (if K > 0 then
              Start_Of (Sec_Rels, Big (Order (K)))
              = End_Of (Sec_Rels, Lens, Big (Order (K - 1))) + Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (K - 1))));
         Pos := End_Of (Sec_Rels, Lens, R) + Gap_Of (Devs, Gap, Sec_Rels, Lens, R);
         if Pos > U32_Last then
            Ok := False;
            return;
         end if;
         pragma Loop_Invariant (Pos in Container.Data_Offset + Lead .. U32_Last);
         pragma Loop_Invariant (Big (Sec_Rels (Big (Order (0)))) = Lead);
         pragma Loop_Invariant
           (for all J in 0 .. K - 1 =>
              Start_Of (Sec_Rels, Big (Order (J + 1)))
              = End_Of (Sec_Rels, Lens, Big (Order (J))) + Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (J))));
         pragma Loop_Invariant
           (Pos = End_Of (Sec_Rels, Lens, Big (Order (K))) + Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (K))));
      end loop;
      pragma Assert
        (for all K in 0 .. N - 1 =>
           (if K + 1 = N then Pos else Start_Of (Sec_Rels, Big (Order (K + 1))))
           = End_Of (Sec_Rels, Lens, Big (Order (K))) + Gap_Of (Devs, Gap, Sec_Rels, Lens, Big (Order (K))));
      Info := Pos;
   end Chain_Data;

   procedure Chain_Blocks (Sections : Section_Array; Firsts : in out U32_Array; Blocks : out Big) is
      N : constant Big := Sections'Length;
   begin
      Blocks := 0;
      Firsts (0) := 0;
      for I in 0 .. N - 1 loop
         if I = 0 or else Sections (I - 1).Tag /= Sections (I).Tag then
            Firsts (Blocks) := U32 (I);
            Blocks := Blocks + 1;
         end if;
         pragma Loop_Invariant (Blocks in 1 .. I + 1);
         pragma Loop_Invariant (Firsts (0) = 0);
         pragma Loop_Invariant (for all Bk in 0 .. Blocks - 1 => Big (Firsts (Bk)) <= I);
         pragma Loop_Invariant (for all Bk in 0 .. Blocks - 2 => Firsts (Bk) < Firsts (Bk + 1));
         pragma Loop_Invariant
           (for all Bk in 0 .. Blocks - 2 =>
              (for all R in Big (Firsts (Bk)) + 1 .. Big (Firsts (Bk + 1)) - 1 =>
                 Sections (R).Tag = Sections (R - 1).Tag));
         pragma Loop_Invariant
           (for all R in Big (Firsts (Blocks - 1)) + 1 .. I => Sections (R).Tag = Sections (R - 1).Tag);
         pragma Loop_Invariant
           (for all Bk in 1 .. Blocks - 1 => Sections (Big (Firsts (Bk))).Tag /= Sections (Big (Firsts (Bk)) - 1).Tag);
      end loop;
      Firsts (Blocks) := U32 (N);
   end Chain_Blocks;

   procedure Lay_Out
     (Sections : Section_Array;
      Devs     : Deviation_Array;
      Pool     : Byte_Array;
      Lens     : U32_Array;
      Files    : out File_Devs;
      Gap      : in out U32_Array;
      Word8    : in out U32_Array;
      Word16   : in out U32_Array;
      Order    : in out U32_Array;
      By_Name  : in out U32_Array;
      Firsts   : in out U32_Array;
      Sec_Rels : in out U32_Array;
      Offsets  : in out U32_Array;
      F        : out Frame;
      Large    : out Boolean;
      Ok       : out Boolean)
   is
      N         : constant Big := Sections'Length;
      Named     : Big;
      Names_Len : Big;
      Lead      : Big;
      Trailing  : Big;
      Info      : Big;
      Blocks    : Big;
   begin
      F := (Lead => 0, Info => Container.Data_Offset, Blocks => 0, Named => 0, Names_Len => 0, Trailing => 0);
      Large := False;
      Index_Devs (Devs, Pool, N, Files, Gap, Word8, Word16, Ok);
      if not Ok then
         return;
      end if;
      Data_Order_Of (Sections, Order, Ok);
      if not Ok then
         return;
      end if;
      Name_Order_Of (Sections, By_Name, Named, Ok);
      if not Ok then
         return;
      end if;
      Name_Offsets_Of (Sections, By_Name, Named, Offsets, Names_Len, Ok);
      if not Ok then
         return;
      end if;
      Lead := (if Files (Data_Lead) = None then 0 else Dev_Len (Devs, Files (Data_Lead)));
      Trailing := (if Files (Trailing_Bytes) = None then 0 else Dev_Len (Devs, Files (Trailing_Bytes)));
      Chain_Data (Sections, Devs, Order, Gap, Lens, Lead, Sec_Rels, Info, Ok);
      if not Ok then
         Large := True;
         return;
      end if;
      Chain_Blocks (Sections, Firsts, Blocks);
      F := (Lead => Lead, Info => Info, Blocks => Blocks, Named => Named, Names_Len => Names_Len, Trailing => Trailing);
      Ok := Framed (F, N);
      Large := not Ok;
   end Lay_Out;

   function Image_Holds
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
      Sec_Rels : U32_Array;
      Lens     : U32_Array;
      Offsets  : U32_Array;
      F        : Frame;
      B        : Byte_Array) return Boolean
   is
     (Sections'First = 0 and then Devs'First = 0 and then Pool'First = 0 and then Gap'First = 0
       and then Word8'First = 0 and then Word16'First = 0 and then Order'First = 0 and then By_Name'First = 0
       and then Firsts'First = 0 and then Sec_Rels'First = 0 and then Lens'First = 0 and then Offsets'First = 0
       and then B'First = 0 and then B'Length = Total (F, Sections'Length)
      and then Header_Image (File, Devs, Pool, Files, F, Sections'Length, B)
      and then Data_Image (Sections, Devs, Pool, Order, Gap, Sec_Rels, Lens, B)
      and then Info_Head_Image (Devs, Pool, Files, F, Sections'Length, B)
      and then Entries_Image (Sections, Firsts, F, B)
      and then Descriptors_Image (Sections, Devs, Pool, Word8, Word16, Sec_Rels, Offsets, F, B)
      and then Names_Image (Sections, Pool, By_Name, Offsets, F, B)
      and then Trailer_Image (Devs, Pool, Files, F, Sections'Length, B));

end Lw.Container_Layout;
