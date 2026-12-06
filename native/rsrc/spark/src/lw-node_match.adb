with Lw.Declared_Tags;
with Lw.Graph_Query;

package body Lw.Node_Match is

   Libd : constant U32 := 16#4c49_6264#;
   Iuvi : constant U32 := 16#4955_5649#;
   Name_Kind : constant U16 := 0;
   Typedef_Depth : constant := 8;
   Dot : constant U8 := Character'Pos ('.');
   Upper_First : constant U8 := Character'Pos ('A');
   Upper_Last : constant U8 := Character'Pos ('Z');
   Case_Gap : constant U8 := Character'Pos ('a') - Character'Pos ('A');
   Letter_V : constant U8 := Character'Pos ('v');
   Letter_I : constant U8 := Character'Pos ('i');
   Letter_M : constant U8 := Character'Pos ('m');

   function Lower (B : U8) return U8 is (if B in Upper_First .. Upper_Last then B + Case_Gap else B);

   function In_Pool (Pool : Bytes; S : Span) return Boolean is (Fits (Pool'Length, Big (S.First), Big (S.Len)));

   function Ends_With_Vi (Pool : Bytes; Name : Span) return Boolean with
     Pre => In_Pool (Pool, Name)
   is
      Stop : constant Big := Big (Name.First) + Big (Name.Len);
   begin
      if Name.Len >= 3 and then Lower (Pool (Stop - 3)) = Dot and then Lower (Pool (Stop - 2)) = Letter_V
        and then Lower (Pool (Stop - 1)) = Letter_I
      then
         return True;
      end if;
      return Name.Len >= 4 and then Lower (Pool (Stop - 4)) = Dot and then Lower (Pool (Stop - 3)) = Letter_V
        and then Lower (Pool (Stop - 2)) = Letter_I and then Lower (Pool (Stop - 1)) = Letter_M;
   end Ends_With_Vi;

   function Same_Text (Pool : Bytes; A : Span; B : Span) return Boolean with
     Pre => In_Pool (Pool, A) and then In_Pool (Pool, B)
   is
   begin
      if A.Len /= B.Len then
         return False;
      end if;
      for K in 0 .. Big (A.Len) - 1 loop
         pragma Assert (Big (A.First) + K < Pool'Length and then Big (B.First) + K < Pool'Length);
         if Lower (Pool (Big (A.First) + K)) /= Lower (Pool (Big (B.First) + K)) then
            return False;
         end if;
      end loop;
      return True;
   end Same_Text;

   function Last_Name (Pool : Bytes; L : Link_Row; Parts : Link_Part_Row_Array; Texts : Text_Table) return Span with
     Pre  => Parts'First = 0,
     Post => In_Pool (Pool, Last_Name'Result)
   is
      Stop : constant Big := Big'Min (Big (L.Parts_First) + Big (L.Parts_Count), Parts'Length);
      Last : Big;
   begin
      for P in Big (L.Parts_First) .. Stop - 1 loop
         if Parts (P).Kind = Name_Kind then
            if Parts (P).Extent = 0 then
               return Empty;
            end if;
            Last := Big (Parts (P).Value) + Big (Parts (P).Extent) - 1;
            if Last >= Texts'Length or else not In_Pool (Pool, Texts (Last).Content) then
               return Empty;
            end if;
            return Texts (Last).Content;
         end if;
      end loop;
      return Empty;
   end Last_Name;

   function Sub_Vi_Match
     (Pool       : Bytes;
      Name       : Span;
      Sections   : Section_Table;
      Link_Lists : Link_List_Row_Array;
      Links      : Link_Row_Array;
      Parts      : Link_Part_Row_Array;
      Texts      : Text_Table) return Match
   is
      Found : U32 := None;
      Count : Length := 0;
      L     : Link_List_Row;
      Stop  : Big;
      Last  : Span;
   begin
      if not In_Pool (Pool, Name) or else not Ends_With_Vi (Pool, Name) then
         return (None, 0);
      end if;
      for S of Sections loop
         if S.Tag = Libd then
            if S.Body_Table /= Code (T_Link_List) or else Big (S.Head) >= Link_Lists'Length then
               return (None, 0);
            end if;
            L := Link_Lists (Big (S.Head));
            Stop := Big'Min (Big (L.Links_First) + Big (L.Links_Count), Links'Length);
            for K in Big (L.Links_First) .. Stop - 1 loop
               pragma Loop_Invariant (Count <= K - Big (L.Links_First));
               if Links (K).Kind = Iuvi then
                  Last := Last_Name (Pool, Links (K), Parts, Texts);
                  if Last.Len /= 0 and then Same_Text (Pool, Last, Name) then
                     Count := Count + 1;
                     if Found = None then
                        Found := U32 (K);
                     end if;
                  end if;
               end if;
            end loop;
            return (Link => (if Count = 1 then Found else None), Candidates => Count);
         end if;
      end loop;
      return (None, 0);
   end Sub_Vi_Match;

   function Image_Row (Sections : Section_Table; Images : Image_Row_Array; Known : Boolean; Id : U32) return U32 is
   begin
      if not Known then
         return None;
      end if;
      for K in Images'Range loop
         if Big (Images (K).Section) < Sections'Length
           and then Sections (Big (Images (K).Section)).Tag = Lw.Declared_Tags.Dsim
           and then U32'Mod (Sections (Big (Images (K).Section)).Id) = Id
         then
            return U32 (K);
         end if;
      end loop;
      return None;
   end Image_Row;

   function Type_Name (Pool : Bytes; Types : Type_Table; Start : U32) return Span is
      Row : U32 := Start;
      T   : Lw.Rows.Type_Row;
   begin
      for Step in 1 .. Typedef_Depth loop
         if Row = None or else Big (Row) >= Types'Length then
            return Empty;
         end if;
         T := Types (Big (Row));
         if T.Has_Label /= 0 then
            return Lw.Graph_Query.Trimmed (Pool, T.Label);
         end if;
         if T.Shape /= Code (Typedef) then
            return Empty;
         end if;
         Row := T.B;
      end loop;
      return Empty;
   end Type_Name;

end Lw.Node_Match;
